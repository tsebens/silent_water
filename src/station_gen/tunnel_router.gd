class_name TunnelRouter
extends RefCounted
## Step 5 of a generated station: route each link's tunnel between the structures siting placed
## (docs/station_generation.md, "Tunnels", M32.5). Works on the 10 m macro height, like the siter.
##
## A tunnel leaves a free tunnel socket straight out of its port for [member TunnelKit.port_run_m], then runs on the
## program's 0.5 m grid in eight directions, turning only by 45 or 90 degrees with room between bends for the kit's
## bend pieces ([method TunnelKit.run_before]), and enters the other socket the same way. The search is A*
## over (cell, heading, run since the last bend), costing metres of run plus a price per bend. A cell is closed when
## the tunnel there would come within [member TunnelKit.keep_out_m] of another structure, a dock's approach or a
## tunnel already routed, touch either structure it joins, leave the site, or meet ground it could never clear. (The
## siter keeps only [member SitingRules.gap_m] between structures, so between the two it joins a tunnel may run
## along a wall.)
##
## The floor is level through each port, each bend piece and the shaft, and ramps evenly over the rest of the
## straights, no steeper than [member TunnelKit.max_slope]. A shaft takes any rise the ramp cannot make, between
## [member TunnelKit.shaft_min_m] and [member TunnelKit.shaft_max_m]; it stands on the straight with the most room
## ([member TunnelKit.shaft_length_m] and the bends' setbacks), at its middle. The route holds when its floor stands
## between [member TunnelKit.clearance_m] and [member TunnelKit.stilt_max_m] above the ground all along it (or in a
## trench no deeper than [member TunnelKit.cut_max_m]) and it is no longer than the link allows, with
## [member TunnelKit.detour_max] for bending round what is in the way. Socket pairs are tried nearest first. Same inputs give the same routes.

const GRID_M: float = StationProgram.GRID_M
## Headings, clockwise from the front (-Z), in grid cells.
const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1),
	Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1)]

const FREE: int = 1
const CLOSED: int = 2


## One routed tunnel.
class Route:
	extends RefCounted
	var a_slot: StringName
	var a_socket: StringName
	var b_slot: StringName
	var b_socket: StringName
	## Waypoints in 0.5 m cells, socket to socket. A shaft is a cell given twice, with two floors.
	var cells: Array[Vector2i] = []
	## Floor height at each waypoint (m).
	var floors: PackedFloat32Array = PackedFloat32Array()
	var length_m: float = 0.0
	var bends: int = 0
	## Height of the shaft (m), 0 when the ramp made the rise.
	var shaft_m: float = 0.0

	## The waypoints in world metres (x, z).
	func points() -> PackedVector2Array:
		var out: PackedVector2Array = PackedVector2Array()
		for c: Vector2i in cells:
			out.append(Vector2(c) * GRID_M)
		return out


## A structure as the router sees it: where its sockets are and how high its floor is.
class End:
	extends RefCounted
	var slot: StringName
	var def: StructureDef
	## Footprint centre on the program grid (m), as the program stores it.
	var centre: Vector2
	var turns: int
	var floor_y: float
	var rect: Rect2

	static func of(spot: StationSiter.Spot) -> End:
		var e: End = End.new()
		e.slot = spot.slot
		e.def = spot.def
		e.centre = (spot.centre / GRID_M).round() * GRID_M
		e.turns = spot.turns
		e.floor_y = roundi(spot.base_y * 100.0) / 100.0
		e.rect = StationSiter.footprint_rect(spot.def, e.centre, spot.turns)
		return e


var kit: TunnelKit
var height: TerrainGrid
var site_centre: Vector2
var site_radius: float
var ends: Array[End] = []
## World rectangles no tunnel may come near: the docks' approaches.
var keep_clear: Array[Rect2] = []
var routes: Array[Route] = []
## Slot to the tunnel sockets already joined.
var used: Dictionary = {}
## Why the last [method link] failed.
var reason: String = ""

# Per-route search state.
var _origin: Vector2i
var _size: Vector2i
var _cells: PackedByteArray
var _lo: float
var _hi: float
var _a: End
var _b: End
var _ground: Dictionary = {}


## A router for the structures [param spots] placed around [param centre] within [param radius].
static func make(tunnel_kit: TunnelKit, terrain_height: TerrainGrid, centre: Vector2, radius: float,
		spots: Array[StationSiter.Spot], siting: SitingRules) -> TunnelRouter:
	var r: TunnelRouter = TunnelRouter.new()
	r.kit = tunnel_kit
	r.height = terrain_height
	r.site_centre = centre
	r.site_radius = radius
	for s: StationSiter.Spot in spots:
		var e: End = End.of(s)
		r.ends.append(e)
		if s.def.kind == &"dock":
			r.keep_clear.append(StationSiter.approach_rect(s.def, e.centre, e.turns, siting))
	return r


func end_of(slot: StringName) -> End:
	for e: End in ends:
		if e.slot == slot:
			return e
	return null


## Route a tunnel from [param a_slot] to [param b_slot] no longer than [param max_length_m] times the kit's
## [member TunnelKit.detour_max], trying the nearest free
## socket pairs first. The route, kept as an obstacle for later ones, or null with [member reason] set.
func link(a_slot: StringName, b_slot: StringName, max_length_m: float) -> Route:
	var a: End = end_of(a_slot)
	var b: End = end_of(b_slot)
	if a == null or b == null:
		reason = "a linked structure is not placed"
		return null
	var pairs: Array = []
	for sa: StructureSocket in _free(a):
		for sb: StructureSocket in _free(b):
			var d: float = _socket(a, sa).distance_to(_socket(b, sb))
			pairs.append([d, String(sa.id), String(sb.id), sa, sb])
	if pairs.is_empty():
		reason = "no free tunnel socket"
		return null
	pairs.sort_custom(func(x: Array, y: Array) -> bool: return StationSiter._less(x.slice(0, 3), y.slice(0, 3)))
	var reasons: PackedStringArray = PackedStringArray()
	for i: int in range(mini(kit.pair_tries, pairs.size())):
		var r: Route = _route(a, pairs[i][3] as StructureSocket, b, pairs[i][4] as StructureSocket, max_length_m)
		if r != null:
			routes.append(r)
			_use(a.slot, r.a_socket)
			_use(b.slot, r.b_socket)
			return r
		if not reasons.has(reason):
			reasons.append(reason)
	reason = ", ".join(reasons)
	return null


func _free(e: End) -> Array[StructureSocket]:
	var out: Array[StructureSocket] = []
	var taken: Dictionary = used.get(e.slot, {})
	for so: StructureSocket in e.def.sockets_of(&"tunnel"):
		if not taken.has(so.id):
			out.append(so)
	return out


func _use(slot: StringName, socket: StringName) -> void:
	if not used.has(slot):
		used[slot] = {}
	(used[slot] as Dictionary)[socket] = true


## A socket's position on the program grid (m).
func _socket(e: End, so: StructureSocket) -> Vector2:
	return (StationSiter.socket_world(e.def, e.centre, e.turns, so) / GRID_M).round() * GRID_M


static func _heading(v: Vector2) -> int:
	return DIRS.find(Vector2i(roundi(signf(v.x)), roundi(signf(v.y))))


## Octants between two headings, 0 to 4.
static func turn_of(d0: int, d1: int) -> int:
	var t: int = posmod(d1 - d0, 8)
	return mini(t, 8 - t)


func _route(a: End, sa: StructureSocket, b: End, sb: StructureSocket, max_length_m: float) -> Route:
	var port: int = roundi(kit.port_run_m / GRID_M)
	var pa: Vector2i = Vector2i((_socket(a, sa) / GRID_M).round())
	var pb: Vector2i = Vector2i((_socket(b, sb) / GRID_M).round())
	var da: int = _heading(StationSiter.socket_facing(sa, a.turns))
	var db: int = _heading(-StationSiter.socket_facing(sb, b.turns))
	var start: Vector2i = pa + DIRS[da] * port
	var goal: Vector2i = pb - DIRS[db] * port
	_a = a
	_b = b
	_lo = minf(a.floor_y, b.floor_y)
	_hi = maxf(a.floor_y, b.floor_y)
	var margin: int = ceili(kit.search_margin_m / GRID_M)
	_origin = Vector2i(mini(start.x, goal.x), mini(start.y, goal.y)) - Vector2i(margin, margin)
	_size = (Vector2i(maxi(start.x, goal.x), maxi(start.y, goal.y)) + Vector2i(margin, margin)) - _origin + Vector2i.ONE
	_cells = PackedByteArray()
	_cells.resize(_size.x * _size.y)
	for stub: Array in [[pa, start, a], [pb, goal, b]]:
		if not _stub_clear(stub[0] as Vector2i, stub[1] as Vector2i, stub[2] as End):
			reason = "a port is blocked"
			return null
	var found: Array[Vector2i] = _search(start, da, goal, db)
	if found.is_empty():
		return null
	var r: Route = Route.new()
	r.a_slot = a.slot
	r.a_socket = sa.id
	r.b_slot = b.slot
	r.b_socket = sb.id
	var line: Array[Vector2i] = [pa]
	line.append_array(found)
	line.append(pb)
	if not _profile(r, line, a.floor_y, b.floor_y, port):
		return null
	if r.bends > kit.max_bends:
		reason = "too many bends"
		return null
	if r.length_m > max_length_m * kit.detour_max:
		reason = "routed tunnel too long"
		return null
	return r


## True when the straight port stub from [param from] to [param to] stays clear of everything but its own structure.
func _stub_clear(from: Vector2i, to: Vector2i, own: End) -> bool:
	var steps: int = maxi(absi(to.x - from.x), absi(to.y - from.y))
	for k: int in range(steps + 1):
		var c: Vector2i = from + (to - from) / maxi(steps, 1) * k
		if _closed_at(Vector2(c) * GRID_M, own):
			return false
	return _free_cell(to)


## The cells from [param start] to [param goal], or empty with [member reason] set.
func _search(start: Vector2i, d_start: int, goal: Vector2i, d_goal: int) -> Array[Vector2i]:
	var run_max: int = ceili(kit.run_before(2) / GRID_M - 1e-4)
	var runs: int = run_max + 1
	var n: int = _size.x * _size.y * 8 * runs
	var best: PackedFloat32Array = PackedFloat32Array()
	best.resize(n)
	best.fill(INF)
	var parent: PackedInt32Array = PackedInt32Array()
	parent.resize(n)
	parent.fill(-1)
	var step: PackedFloat32Array = PackedFloat32Array([GRID_M, GRID_M * sqrt(2.0)])
	var s0: int = _state(start, d_start, run_max, runs)
	best[s0] = 0.0
	var heap: Array = []
	var counter: int = 0
	_push(heap, [_h(start, goal), counter, s0])
	var expanded: int = 0
	while not heap.is_empty():
		var top: Array = _pop(heap)
		var s: int = top[2]
		var run: int = s % runs
		var d: int = (s / runs) % 8
		var idx: int = s / runs / 8
		var g: float = best[s]
		if float(top[0]) > g + _h(_cell(idx), goal) + 1e-4:
			continue
		var c: Vector2i = _cell(idx)
		if c == goal:
			var t: int = turn_of(d, d_goal)
			if t == 0 or (t <= 2 and run * GRID_M >= kit.run_before(t) - 1e-4):
				return _trace(s, parent, runs)
			# Arrived at the wrong heading: carry on through, to come back round.
		expanded += 1
		if expanded > kit.max_expansions:
			reason = "route search gave up"
			return []
		for turn: int in [0, -1, 1, -2, 2]:
			if turn != 0 and run * GRID_M < kit.run_before(absi(turn)) - 1e-4:
				continue
			var nd: int = posmod(d + turn, 8)
			var nc: Vector2i = c + DIRS[nd]
			if not _free_cell(nc):
				continue
			var cost: float = step[nd % 2]
			if absi(turn) == 1:
				cost += kit.bend_cost_45_m
			elif absi(turn) == 2:
				cost += kit.bend_cost_90_m
			var ns: int = _state(nc, nd, mini(run + 1, run_max) if turn == 0 else 1, runs)
			var ng: float = g + cost
			if ng < best[ns]:
				best[ns] = ng
				parent[ns] = s
				counter += 1
				_push(heap, [ng + _h(nc, goal), counter, ns])
	reason = "no clear route"
	return []


func _state(c: Vector2i, d: int, run: int, runs: int) -> int:
	return (((c.y - _origin.y) * _size.x + (c.x - _origin.x)) * 8 + d) * runs + run


func _cell(idx: int) -> Vector2i:
	return _origin + Vector2i(idx % _size.x, idx / _size.x)


## Octile distance (m): never more than the run left.
func _h(c: Vector2i, goal: Vector2i) -> float:
	var dx: int = absi(goal.x - c.x)
	var dz: int = absi(goal.y - c.y)
	return (maxi(dx, dz) - mini(dx, dz)) * GRID_M + mini(dx, dz) * GRID_M * sqrt(2.0)


func _trace(s: int, parent: PackedInt32Array, runs: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var at: int = s
	while at >= 0:
		out.push_front(_cell(at / runs / 8))
		at = parent[at]
	return out


## True when a tunnel's centre line may pass through [param c]. Decided once per cell per route.
func _free_cell(c: Vector2i) -> bool:
	var local: Vector2i = c - _origin
	if local.x < 0 or local.y < 0 or local.x >= _size.x or local.y >= _size.y:
		return false
	var i: int = local.y * _size.x + local.x
	if _cells[i] == 0:
		var p: Vector2 = Vector2(c) * GRID_M
		var closed: bool = _closed_at(p, null)
		if not closed:
			var gy: float = _ground_at(c)
			closed = gy > _hi - kit.clearance_m + kit.cut_max_m or gy < _lo - kit.stilt_max_m
		_cells[i] = CLOSED if closed else FREE
	return _cells[i] == FREE


## True when a tunnel centred at [param p] would come too near a structure (but [param own]), a dock's approach or a
## routed tunnel, or leave the site. The two structures being joined need only not be touched.
func _closed_at(p: Vector2, own: End) -> bool:
	var half: float = kit.width_m * 0.5
	if p.distance_to(site_centre) > site_radius + kit.search_margin_m:
		return true
	for e: End in ends:
		var grow: float = half if (e == _a or e == _b) else half + kit.keep_out_m
		if e != own and e.rect.grow(grow).has_point(p):
			return true
	for r: Rect2 in keep_clear:
		if r.grow(half).has_point(p):
			return true
	var apart: float = kit.width_m + kit.keep_out_m
	for t: Route in routes:
		var pts: PackedVector2Array = t.points()
		for k: int in range(pts.size() - 1):
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[k], pts[k + 1])) < apart:
				return true
	return false


func _ground_at(c: Vector2i) -> float:
	if not _ground.has(c):
		_ground[c] = height.sample(c.x * GRID_M, c.y * GRID_M)
	return float(_ground[c])


## Waypoints and floors of [param r] from the full cell [param line] (socket, port stub, search, port stub, socket),
## from floor [param fa] to [param fb]. False with [member reason] set when the floor cannot meet the ground.
## True when the step from d0 to d1 reaches within `half` of `at` (a little slack, so a step that only meets the
## window's edge stays out of it).
static func _touches(d0: float, d1: float, at: float, half: float) -> bool:
	return d0 < at + half - 1e-3 and d1 > at - half + 1e-3


func _profile(r: Route, line: Array[Vector2i], fa: float, fb: float, port: int) -> bool:
	# Expand the stubs into single cells so every cell of the line is one step from the next.
	var cells: Array[Vector2i] = []
	for k: int in range(line.size() - 1):
		var from: Vector2i = line[k]
		var to: Vector2i = line[k + 1]
		var steps: int = maxi(absi(to.x - from.x), absi(to.y - from.y))
		for s: int in range(steps):
			cells.append(from + (to - from) / steps * s)
	cells.append(line[line.size() - 1])
	var last: int = cells.size() - 1
	var i_a: int = port
	var i_b: int = last - port
	var dist: PackedFloat32Array = PackedFloat32Array([0.0])
	for k: int in range(1, cells.size()):
		dist.append(dist[k - 1] + Vector2(cells[k] - cells[k - 1]).length() * GRID_M)
	# Waypoints: the ends, the ports' ends and every bend, with its turn in octants.
	var keep: Array[int] = []
	var turns: Dictionary = {}
	for k: int in range(cells.size()):
		var t: int = 0
		if k > 0 and k < last:
			t = turn_of(_heading(Vector2(cells[k] - cells[k - 1])), _heading(Vector2(cells[k + 1] - cells[k])))
		if k == 0 or k == last or k == i_a or k == i_b or t > 0:
			keep.append(k)
			turns[k] = t
			if t > 0:
				r.bends += 1
	# Each step is level (ports, bends, the shaft) or ramps.
	var level: PackedByteArray = PackedByteArray()
	level.resize(last)
	# A step is level when any of it lies within a bend's setback, so the level stretch covers the bend piece.
	for j: int in range(last):
		level[j] = 1 if (j < i_a or j >= i_b) else 0
		for k: int in keep:
			if int(turns[k]) > 0 and _touches(dist[j], dist[j + 1], dist[k], kit.setback(turns[k])):
				level[j] = 1
	var rise: float = fb - fa
	var ramp_len: float = _ramp_length(level, dist)
	var shaft_at: int = -1
	var shaft: float = 0.0
	if absf(rise) > kit.max_slope * ramp_len + 1e-4:
		shaft_at = _shaft_cell(keep, level, dist, i_a, i_b)
		if shaft_at < 0:
			reason = "no straight long enough for the shaft"
			return false
		for j: int in range(last):
			if _touches(dist[j], dist[j + 1], dist[shaft_at], kit.shaft_length_m * 0.5):
				level[j] = 1
		ramp_len = _ramp_length(level, dist)
		shaft = maxf(absf(rise) - kit.max_slope * ramp_len, minf(absf(rise), kit.shaft_min_m))
		if shaft > kit.shaft_max_m:
			reason = "too steep for the shaft"
			return false
	var slope: float = (rise - signf(rise) * shaft) / ramp_len if ramp_len > 0.0 else 0.0
	if absf(slope) > kit.max_slope + 1e-4:
		reason = "too steep for the shaft"
		return false
	# Walk the floor, checking it against the ground at every cell between the sockets.
	var floors: PackedFloat32Array = PackedFloat32Array([fa])
	var after_shaft: float = fa
	for k: int in range(1, cells.size()):
		var f: float = floors[k - 1] + (0.0 if level[k - 1] == 1 else slope * (dist[k] - dist[k - 1]))
		if k - 1 == shaft_at:
			f += signf(rise) * shaft
		floors.append(f)
		if k == shaft_at:
			after_shaft = f + signf(rise) * shaft
		var lo: float = f
		var hi: float = after_shaft if k == shaft_at else f
		var g: float = _ground_at(cells[k])
		if k < last and (minf(lo, hi) - g < kit.clearance_m - kit.cut_max_m or maxf(lo, hi) - g > kit.stilt_max_m):
			reason = "floor cannot meet the ground"
			return false
	if absf(floors[last] - fb) > 0.01:
		reason = "the floor does not meet the far port"
		return false
	r.shaft_m = shaft
	r.length_m = dist[last] + shaft
	if shaft_at >= 0 and not keep.has(shaft_at):
		keep.append(shaft_at)
		keep.sort()
	for k: int in keep:
		r.cells.append(cells[k])
		r.floors.append(floors[k])
		if k == shaft_at:
			r.cells.append(cells[k])
			r.floors.append(floors[k] + signf(rise) * shaft)
	return true


## Length (m) of the steps of the line that ramp.
static func _ramp_length(level: PackedByteArray, dist: PackedFloat32Array) -> float:
	var total: float = 0.0
	for j: int in range(level.size()):
		if level[j] == 0:
			total += dist[j + 1] - dist[j]
	return total


## The cell at the middle of the free stretch of the straight between the ports' ends with the most room for a shaft,
## or -1 when none has [member TunnelKit.shaft_length_m]. Free means clear of the bends' setbacks.
func _shaft_cell(keep: Array[int], level: PackedByteArray, dist: PackedFloat32Array, i_a: int, i_b: int) -> int:
	var best: int = -1
	var best_room: float = 0.0
	for n: int in range(keep.size() - 1):
		var k0: int = keep[n]
		var k1: int = keep[n + 1]
		if k0 < i_a or k1 > i_b:
			continue
		# The free stretch: the steps of this straight that ramp.
		var j0: int = -1
		var j1: int = -1
		for j: int in range(k0, k1):
			if level[j] == 0:
				if j0 < 0:
					j0 = j
				j1 = j + 1
		if j0 < 0:
			continue
		var room: float = dist[j1] - dist[j0]
		if room + 1e-4 < kit.shaft_length_m or room <= best_room:
			continue
		var middle: float = (dist[j0] + dist[j1]) * 0.5
		var at: int = j0
		for k: int in range(j0, j1 + 1):
			if absf(dist[k] - middle) < absf(dist[at] - middle):
				at = k
		if dist[at] - dist[j0] + 1e-4 < kit.shaft_length_m * 0.5 or dist[j1] - dist[at] + 1e-4 < kit.shaft_length_m * 0.5:
			continue
		best = at
		best_room = room
	return best


# Binary heap of [f, counter, state], least f first, ties by counter so the order never depends on the platform.
static func _push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i: int = heap.size() - 1
	while i > 0:
		var p: int = (i - 1) / 2
		if not _before(heap[i], heap[p]):
			break
		var t: Variant = heap[i]
		heap[i] = heap[p]
		heap[p] = t
		i = p


static func _pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i: int = 0
	var n: int = heap.size()
	while true:
		var l: int = i * 2 + 1
		var m: int = i
		if l < n and _before(heap[l], heap[m]):
			m = l
		if l + 1 < n and _before(heap[l + 1], heap[m]):
			m = l + 1
		if m == i:
			break
		var t: Variant = heap[i]
		heap[i] = heap[m]
		heap[m] = t
		i = m
	return top


static func _before(x: Array, y: Array) -> bool:
	return float(x[0]) < float(y[0]) or (float(x[0]) == float(y[0]) and int(x[1]) < int(y[1]))

