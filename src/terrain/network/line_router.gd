class_name LineRouter
extends RefCounted
## Routes a cable over the macro grid as a least-cost path. Cost rises with slope and with crossing chasm or
## cliff cells, but every cell is reachable, so a route is always returned. The cell path is then pulled taut,
## rounded and draped on the terrain (see [RouteSmoothing]). Deterministic for the same grid and endpoints.

const _NEIGHBOURS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]
## A straight shortcut replaces a stretch of path when it costs at most this much of it. No slack: on generated
## maps any more let a straight run cross detail relief the macro grid cannot see (measured, #1885).
const SHORTCUT_SLACK: float = 1.0

## A route may be at most this much longer than the route with no height-change cost.
const MAX_DETOUR: float = 1.25
## Multiples of the tuned height-change cost tried for each route.
const COST_SCALES: Array[float] = [1.0, 2.0, 4.0, 8.0]

var _heights: TerrainGrid
## Metres to the nearest chasm / cliff per cell (0 on its footprint); null when the terrain has none.
var _chasm: TerrainGrid
var _cliff: TerrainGrid
var _tuning: NetworkTuning
## The height-change cost in force for the search being run.
var _hcc: float = 0.0
## Cables already laid through each cell ([method occupy]); empty until the first.
## Search once, at the tuned height-change cost, without trying stiffer costs: a rough route, about a fifth of the
## work, for seeing which way a line goes (#2309).
var quick: bool = false
var _taken: PackedInt32Array = PackedInt32Array()
## Ends of the route being searched, near which sharing a cell is free.
var _ends: PackedVector2Array = PackedVector2Array()


func _init(heights: TerrainGrid, chasm: TerrainGrid, cliff: TerrainGrid, tuning: NetworkTuning) -> void:
	_heights = heights
	_chasm = chasm
	_cliff = cliff
	_tuning = tuning
	_hcc = tuning.height_change_cost


## Route from world (x, z) [param from] to [param to]: a polyline of world points (x, height, z), at most half
## a cell between points, running exactly from one endpoint to the other.
func route(from: Vector2, to: Vector2) -> PackedVector3Array:
	return route_stages(from, to)[&"polyline"] as PackedVector3Array


## The stages of [method route], for measuring: &"raw" (cell path), &"taut" (after shortcut), &"smooth" (after
## chaikin), all plan views as PackedVector2Array, and &"polyline" (the draped result, PackedVector3Array).
func route_stages(from: Vector2, to: Vector2) -> Dictionary:
	_ends = PackedVector2Array([from, to])
	var want: float = _tuning.height_change_cost
	if quick:
		var once: Dictionary = _stages(from, to, want)
		_hcc = want
		return once
	var best: Dictionary = _stages(from, to, 0.0)
	if want > 0.0:
		var ref_len: float = RouteSmoothing.length(best[&"polyline"])
		var best_climb: float = _climb_per_m(best[&"polyline"])
		# The grid sees only part of the climb, so a stiffer cost is also tried; the least climb that stays within
		# the detour bound wins, and the route with no height-change cost is the fallback.
		for scale: float in COST_SCALES:
			var cand: Dictionary = _stages(from, to, want * scale)
			var pl: PackedVector3Array = cand[&"polyline"]
			var climb: float = _climb_per_m(pl)
			if RouteSmoothing.length(pl) <= ref_len * MAX_DETOUR and climb < best_climb:
				best = cand
				best_climb = climb
	_hcc = want
	return best


## Climb per metre of route, as the grid shows it.
func _climb_per_m(pl: PackedVector3Array) -> float:
	var climb: float = 0.0
	for k: int in range(1, pl.size()):
		climb += absf(pl[k].y - pl[k - 1].y)
	return climb / maxf(RouteSmoothing.length(pl), 0.001)


func _stages(from: Vector2, to: Vector2, cost: float) -> Dictionary:
	_hcc = cost
	var a: Vector2i = _heights.world_to_cell(from.x, from.y)
	var b: Vector2i = _heights.world_to_cell(to.x, to.y)
	var cells: PackedInt32Array = _search(_heights.index(a.x, a.y), _heights.index(b.x, b.y))
	var pts: PackedVector2Array = PackedVector2Array()
	var cum: PackedFloat64Array = PackedFloat64Array()
	var total: float = 0.0
	for k: int in range(cells.size()):
		var c: int = cells[k]
		if k > 0:
			total += _step_cost(cells[k - 1], c)
		cum.append(total)
		pts.append(_heights.cell_to_world(c % _heights.nx, c / _heights.nx))
	_fan(pts, from, false)
	_fan(pts, to, true)
	pts[0] = from
	pts[pts.size() - 1] = to
	var taut: PackedVector2Array = RouteSmoothing.shortcut(pts, cum, _segment_cost, SHORTCUT_SLACK)
	var smooth: PackedVector2Array = RouteSmoothing.chaikin(taut, 2)
	return {
		&"raw": pts,
		&"taut": taut,
		&"smooth": smooth,
		&"polyline": RouteSmoothing.drape(smooth, _heights, _heights.cell_m * 0.5),
	}


## Shift the cell path [param pts] near one end so it starts at [param end] rather than its cell's centre, the
## shift fading out over [member NetworkTuning.shared_route_free_m]. Cables leaving one junction from glands a metre
## or so apart then run side by side out of it instead of weaving through the same cell centres (#2309).
func _fan(pts: PackedVector2Array, end: Vector2, at_end: bool) -> void:
	var n: int = pts.size()
	var first: int = n - 1 if at_end else 0
	var shift: Vector2 = end - pts[first]
	var free: float = maxf(_tuning.shared_route_free_m, 0.001)
	var run: float = 0.0
	for k: int in range(n):
		var i: int = n - 1 - k if at_end else k
		if k > 0:
			run += pts[i].distance_to(pts[i + 1 if at_end else i - 1])
		var w: float = 1.0 - run / free
		if w <= 0.0:
			return
		pts[i] += shift * w


## Route markers for a polyline from [method route], at the tuned spacing.
func markers_for(polyline: PackedVector3Array) -> PackedVector3Array:
	return RouteSmoothing.markers(polyline, _tuning.marker_spacing_m)


## Cost of moving between two adjacent cells: distance, plus the climb, plus a penalty for entering a chasm or
## cliff cell, scaled to the distance covered.
func _step_cost(from_idx: int, to_idx: int) -> float:
	var ax: int = from_idx % _heights.nx
	var az: int = from_idx / _heights.nx
	var bx: int = to_idx % _heights.nx
	var bz: int = to_idx / _heights.nx
	var d: float = _heights.cell_m * (1.0 if ax == bx or az == bz else 1.41421356)
	var climb: float = absf(_heights.data[to_idx] - _heights.data[from_idx])
	return d + (_tuning.slope_cost + _hcc) * climb + _penalty(to_idx) * d / _heights.cell_m


## Record [param polyline] as laid: every cell it passes through costs a later route
## [member NetworkTuning.shared_route_cost] more to enter, once per cable.
func occupy(polyline: PackedVector3Array) -> void:
	if _taken.is_empty():
		_taken.resize(_heights.nx * _heights.nz)
	var seen: Dictionary = {}
	for k: int in range(polyline.size()):
		var a: Vector3 = polyline[k]
		var b: Vector3 = polyline[mini(k + 1, polyline.size() - 1)]
		var n: int = maxi(1, int(ceil(Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)) / (_heights.cell_m * 0.25))))
		for s: int in range(n + 1):
			var p: Vector3 = a.lerp(b, float(s) / n)
			var c: Vector2i = _heights.world_to_cell(p.x, p.z)
			if c.x < 0 or c.y < 0 or c.x >= _heights.nx or c.y >= _heights.nz:
				continue
			var idx: int = _heights.index(c.x, c.y)
			if not seen.has(idx):
				seen[idx] = true
				_taken[idx] += 1


func _penalty(idx: int) -> float:
	var p: float = _shared(idx)
	if _chasm != null and _chasm.data[idx] <= 0.0:
		p += _tuning.chasm_cost
	if _cliff != null and _cliff.data[idx] <= _heights.cell_m * 0.5:
		p += _tuning.cliff_cost
	return p


## Cost of entering a cell other cables already lie in: none near either end of the route being searched.
func _shared(idx: int) -> float:
	if _taken.is_empty() or _taken[idx] == 0 or _tuning.shared_route_cost <= 0.0:
		return 0.0
	var c: Vector2 = Vector2(_heights.x_of(idx % _heights.nx), _heights.z_of(idx / _heights.nx))
	for e: Vector2 in _ends:
		if c.distance_to(e) <= _tuning.shared_route_free_m:
			return 0.0
	return _tuning.shared_route_cost * _taken[idx]


## Cost of a straight run, sampled at quarter-cell steps (fine enough not to skip a rise) with the same terms
## as [method _step_cost], so the climb and descent over a rise count.
func _segment_cost(a: Vector2, b: Vector2) -> float:
	var step: float = _heights.cell_m * 0.25
	var n: int = maxi(1, int(ceil(a.distance_to(b) / step)))
	var s: float = a.distance_to(b) / n
	var total: float = 0.0
	var prev: float = _heights.sample(a.x, a.y)
	for k: int in range(1, n + 1):
		var p: Vector2 = a.lerp(b, float(k) / n)
		var h: float = _heights.sample(p.x, p.y)
		var cell: Vector2i = _heights.world_to_cell(p.x, p.y)
		total += s + (_tuning.slope_cost + _hcc) * absf(h - prev) + _penalty(_heights.index(cell.x, cell.y)) * s / _heights.cell_m
		prev = h
	return total


## Dijkstra over the 8-connected grid; returns cell indices from start to goal.
func _search(start: int, goal: int) -> PackedInt32Array:
	var nx: int = _heights.nx
	var nz: int = _heights.nz
	var dist: PackedFloat64Array = PackedFloat64Array()
	dist.resize(nx * nz)
	dist.fill(INF)
	var prev: PackedInt32Array = PackedInt32Array()
	prev.resize(nx * nz)
	prev.fill(-1)
	var heap_key: PackedFloat64Array = PackedFloat64Array()
	var heap_id: PackedInt32Array = PackedInt32Array()
	dist[start] = 0.0
	_push(heap_key, heap_id, 0.0, start)
	while not heap_id.is_empty():
		var cur: int = heap_id[0]
		var key: float = heap_key[0]
		_pop(heap_key, heap_id)
		if key > dist[cur]:
			continue
		if cur == goal:
			break
		var ci: int = cur % nx
		var cj: int = cur / nx
		for off: Vector2i in _NEIGHBOURS:
			var ni: int = ci + off.x
			var nj: int = cj + off.y
			if ni < 0 or nj < 0 or ni >= nx or nj >= nz:
				continue
			var nidx: int = nj * nx + ni
			var nd: float = key + _step_cost(cur, nidx)
			if nd < dist[nidx]:
				dist[nidx] = nd
				prev[nidx] = cur
				_push(heap_key, heap_id, nd, nidx)
	var path: PackedInt32Array = PackedInt32Array()
	var at: int = goal
	while at != -1:
		path.append(at)
		at = prev[at]
	path.reverse()
	return path


## Binary min-heap on (key, id); the id breaks ties so order never depends on insertion luck.
static func _less(ka: float, ia: int, kb: float, ib: int) -> bool:
	return ka < kb or (ka == kb and ia < ib)


static func _push(keys: PackedFloat64Array, ids: PackedInt32Array, key: float, id: int) -> void:
	keys.append(key)
	ids.append(id)
	var k: int = keys.size() - 1
	while k > 0:
		var parent: int = (k - 1) / 2
		if not _less(keys[k], ids[k], keys[parent], ids[parent]):
			break
		_swap(keys, ids, k, parent)
		k = parent


static func _pop(keys: PackedFloat64Array, ids: PackedInt32Array) -> void:
	var last: int = keys.size() - 1
	keys[0] = keys[last]
	ids[0] = ids[last]
	keys.resize(last)
	ids.resize(last)
	var k: int = 0
	while true:
		var l: int = 2 * k + 1
		var r: int = l + 1
		var m: int = k
		if l < last and _less(keys[l], ids[l], keys[m], ids[m]):
			m = l
		if r < last and _less(keys[r], ids[r], keys[m], ids[m]):
			m = r
		if m == k:
			break
		_swap(keys, ids, k, m)
		k = m


static func _swap(keys: PackedFloat64Array, ids: PackedInt32Array, a: int, b: int) -> void:
	var tk: float = keys[a]
	keys[a] = keys[b]
	keys[b] = tk
	var ti: int = ids[a]
	ids[a] = ids[b]
	ids[b] = ti
