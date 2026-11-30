class_name TerrainTerritory
extends RefCounted
## Stage 5, the start point and the apex territory, on the 10 m grid. A port of
## tools/terrain_sketch/terrain_sketch/territory.py.
##
## - The start is a random cell among the shallowest share of the map, inside the edge margin, so a dive drops
##   onto seabed quickly.
## - The territory is seeded at a random cell among the deepest share and flooded upward: cells join in the order
##   a rising level reaches them, connectivity respected, until it covers its share of the map. It follows depth,
##   not distance: it fills a pit before spilling over the rim. This is a priority flood seeded at one cell.
##
## Static and self-contained. Same seed and inputs give the same result.

class Result:
	extends RefCounted
	## World (x, z, y) of the start point and the apex seed.
	var start: Vector3 = Vector3.ZERO
	var start_cell: Vector2i = Vector2i.ZERO
	var apex_seed: Vector3 = Vector3.ZERO
	var apex_cell: Vector2i = Vector2i.ZERO
	## One byte per cell, row-major: 1 inside the territory.
	var territory: PackedByteArray = PackedByteArray()
	var cell_count: int = 0
	## The flood level the territory reached (world y).
	var level: float = 0.0
	## Water inside the territory below the level, m3, over the real seabed.
	var pool_volume: float = 0.0
	## The map's total water, m3: every cell from the seabed up to y = 0.
	var water_volume: float = 0.0
	## The pool's share of the map's water, and the territory's share of the map's area.
	var volume_share: float = 0.0
	var area_share: float = 0.0
	var log: PackedStringArray = PackedStringArray()
	var elapsed_ms: int = 0

	func contains(grid: TerrainGrid, x: float, z: float) -> bool:
		var c: Vector2i = grid.world_to_cell(x, z)
		return territory[c.y * grid.nx + c.x] != 0


## Pick the start and flood the territory.
static func run(height: TerrainGrid, rules: TerrainRules, seed_value: int) -> Result:
	var t0: int = Time.get_ticks_msec()
	var lr: LayoutRules = rules.layout
	var res: Result = Result.new()
	var nx: int = height.nx
	var nz: int = height.nz
	var margin_cells: int = int(ceil(lr.edge_margin_m / height.cell_m - 1.0e-6))
	var inner: PackedByteArray = PackedByteArray()
	inner.resize(nx * nz)
	var vals: PackedFloat32Array = PackedFloat32Array()
	for j: int in range(nz):
		for i: int in range(nx):
			if mini(mini(i, nx - 1 - i), mini(j, nz - 1 - j)) >= margin_cells:
				inner[j * nx + i] = 1
				vals.append(height.data[j * nx + i])
	if vals.is_empty():
		res.territory.resize(nx * nz)
		res.log.append("territory: no cells inside the %.0f m margin" % lr.edge_margin_m)
		res.elapsed_ms = Time.get_ticks_msec() - t0
		return res
	var sorted: PackedFloat32Array = vals.duplicate()
	sorted.sort()
	var shallow_min: float = _quantile(sorted, 1.0 - lr.start_shallowest_frac)
	var deep_max: float = _quantile(sorted, lr.apex_deepest_frac)
	var shallow: PackedInt32Array = PackedInt32Array()
	var deep: PackedInt32Array = PackedInt32Array()
	for q: int in range(nx * nz):
		if inner[q] == 0:
			continue
		if height.data[q] >= shallow_min:
			shallow.append(q)
		if height.data[q] <= deep_max:
			deep.append(q)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 6271 + 7177
	var sq: int = shallow[rng.randi_range(0, shallow.size() - 1)]
	var aq: int = deep[rng.randi_range(0, deep.size() - 1)]
	res.start_cell = Vector2i(sq % nx, sq / nx)
	res.apex_cell = Vector2i(aq % nx, aq / nx)
	var sw: Vector2 = height.cell_to_world(res.start_cell.x, res.start_cell.y)
	var aw: Vector2 = height.cell_to_world(res.apex_cell.x, res.apex_cell.y)
	res.start = Vector3(sw.x, sw.y, height.data[sq])
	res.apex_seed = Vector3(aw.x, aw.y, height.data[aq])
	res.water_volume = water_volume(height)
	var radius: int = int(ceil(lr.min_passage_m / height.cell_m - 1.0e-6)) if lr.min_passage_m > 0.0 else 0
	var fl: Flood = flood_pool(height, aq, radius, lr.volume_frac * res.water_volume)
	res.territory = fl.mask
	res.cell_count = fl.count
	res.level = fl.level
	res.pool_volume = fl.volume
	res.volume_share = fl.volume / res.water_volume if res.water_volume > 0.0 else 0.0
	res.area_share = float(fl.count) / (nx * nz)
	res.elapsed_ms = Time.get_ticks_msec() - t0
	res.log.append("start: (%.0f, %.0f) at %.0f m, one of %d shallowest cells" % [sw.x, sw.y, res.start.z, shallow.size()])
	res.log.append("apex seed: (%.0f, %.0f) at %.0f m, one of %d deepest cells" % [aw.x, aw.y, res.apex_seed.z, deep.size()])
	res.log.append("territory: %d cells (%.1f%% of the map, %.1f%% of its water), flooded to %.0f m, passage radius %d" % [
			res.cell_count, 100.0 * res.area_share, 100.0 * res.volume_share, res.level, radius])
	res.log.append("layout: %d ms" % res.elapsed_ms)
	return res


class Flood:
	extends RefCounted
	var mask: PackedByteArray = PackedByteArray()
	var count: int = 0
	var level: float = 0.0
	## Pool volume, m3 (set by [method TerrainTerritory.flood_pool]).
	var volume: float = 0.0


## The map's total water, m3: sum of (0 - seabed) over cells below the surface, times the cell area.
static func water_volume(height: TerrainGrid) -> float:
	var total: float = 0.0
	for h: float in height.data:
		if h < 0.0:
			total += -h
	return total * height.cell_m * height.cell_m


## Direct sum of the pool: (level - seabed) over mask cells that lie below the level, times the cell area.
static func pool_volume(height: TerrainGrid, mask: PackedByteArray, level: float) -> float:
	var total: float = 0.0
	for q: int in range(mask.size()):
		if mask[q] != 0 and height.data[q] < level:
			total += level - height.data[q]
	return total * height.cell_m * height.cell_m


## The ball flood: floods the seabed thickened by [param radius] cells (grey dilation) from [param seed_cell] until
## the pool holds [param target_volume] m3, then dilates the mask by the same radius. The flood can only pass
## gaps at least 2 * radius + 1 cells wide. Radius 0 is the plain priority flood. The level stops mid-rise when
## the target falls inside a rise, so the pool hits the target exactly (radius 0); with a radius the final dilation
## adds a ring and the earliest prefix that reaches the target is used.
static func flood_pool(height: TerrainGrid, seed_cell: int, radius: int, target_volume: float) -> Flood:
	var nx: int = height.nx
	var nz: int = height.nz
	var area: float = height.cell_m * height.cell_m
	var ground: PackedFloat32Array = TerritoryDilation.dilate_max(height.data, nx, nz, radius)
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(nx * nz)
	var heap: MinHeap = MinHeap.new()
	heap.push(ground[seed_cell], seed_cell)
	seen[seed_cell] = 1
	var order: PackedInt32Array = PackedInt32Array()
	var levels: PackedFloat64Array = PackedFloat64Array()
	var level: float = ground[seed_cell]
	var vol: float = 0.0
	var stop_level: float = level
	var done_level: bool = false
	while not heap.is_empty():
		var q: int = heap.pop_index()
		var key: float = heap.last_key
		if key > level:
			var rise: float = (key - level) * order.size() * area
			if order.size() > 0 and vol + rise >= target_volume:
				stop_level = level + (target_volume - vol) / (order.size() * area)
				done_level = true
				break
			vol += rise
			level = key
		order.append(q)
		levels.append(level)
		vol += (level - height.data[q]) * area
		stop_level = level
		if vol >= target_volume:
			done_level = true
			break
		var i: int = q % nx
		var j: int = q / nx
		for dj: int in range(-1, 2):
			for di: int in range(-1, 2):
				var ii: int = i + di
				var jj: int = j + dj
				if ii < 0 or jj < 0 or ii >= nx or jj >= nz:
					continue
				var r: int = jj * nx + ii
				if seen[r] != 0:
					continue
				seen[r] = 1
				heap.push(maxf(ground[r], level), r)
	var k: int = order.size()
	if k == 0:
		return Flood.new()
	var out: Flood = Flood.new()
	if radius > 0 and done_level and k > 1:
		# The ring the dilation adds also holds water: take the shortest prefix whose final pool reaches the target.
		var lo: int = 1
		var hi: int = k
		while lo < hi:
			var mid: int = (lo + hi) / 2
			var m: Flood = _finish(height, order, mid, levels[mid - 1], radius)
			if m.volume >= target_volume:
				hi = mid
			else:
				lo = mid + 1
		out = _finish(height, order, lo, levels[lo - 1] if lo < k else stop_level, radius)
	else:
		out = _finish(height, order, k, stop_level, radius)
	return out


static func _finish(height: TerrainGrid, order: PackedInt32Array, k: int, level: float, radius: int) -> Flood:
	var core: PackedByteArray = PackedByteArray()
	core.resize(height.nx * height.nz)
	for t: int in range(k):
		core[order[t]] = 1
	var out: Flood = Flood.new()
	out.mask = TerritoryDilation.dilate_mask(core, height.nx, height.nz, radius)
	for b: int in out.mask:
		out.count += b
	out.level = level
	out.volume = pool_volume(height, out.mask, level)
	return out


## Cells in the order a level rising from [param seed_cell] (a flat index) reaches them; the first [param n_cells]
## are marked. Eight-connected, like the prototype.
static func flood(height: TerrainGrid, seed_cell: int, n_cells: int) -> Flood:
	var nx: int = height.nx
	var nz: int = height.nz
	var out: Flood = Flood.new()
	out.mask.resize(nx * nz)
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(nx * nz)
	var heap: MinHeap = MinHeap.new()
	heap.push(height.data[seed_cell], seed_cell)
	seen[seed_cell] = 1
	out.level = height.data[seed_cell]
	while not heap.is_empty() and out.count < n_cells:
		var q: int = heap.pop_index()
		out.level = maxf(out.level, heap.last_key)
		out.mask[q] = 1
		out.count += 1
		var i: int = q % nx
		var j: int = q / nx
		for dj: int in range(-1, 2):
			for di: int in range(-1, 2):
				var ii: int = i + di
				var jj: int = j + dj
				if ii < 0 or jj < 0 or ii >= nx or jj >= nz:
					continue
				var r: int = jj * nx + ii
				if seen[r] != 0:
					continue
				seen[r] = 1
				heap.push(maxf(height.data[r], out.level), r)
	return out


## A binary min-heap of (key, index), ordered by key then index so equal levels pop deterministically.
class MinHeap:
	extends RefCounted
	var keys: PackedFloat64Array = PackedFloat64Array()
	var idx: PackedInt32Array = PackedInt32Array()
	## Key of the entry [method pop_index] returned last.
	var last_key: float = 0.0

	func is_empty() -> bool:
		return idx.is_empty()

	func _less(a: int, b: int) -> bool:
		return keys[a] < keys[b] or (keys[a] == keys[b] and idx[a] < idx[b])

	func _swap(a: int, b: int) -> void:
		var k: float = keys[a]
		keys[a] = keys[b]
		keys[b] = k
		var x: int = idx[a]
		idx[a] = idx[b]
		idx[b] = x

	func push(key: float, index: int) -> void:
		keys.append(key)
		idx.append(index)
		var c: int = idx.size() - 1
		while c > 0:
			var p: int = (c - 1) / 2
			if not _less(c, p):
				break
			_swap(c, p)
			c = p

	func pop_index() -> int:
		var top: int = idx[0]
		last_key = keys[0]
		var n: int = idx.size() - 1
		keys[0] = keys[n]
		idx[0] = idx[n]
		keys.resize(n)
		idx.resize(n)
		var p: int = 0
		while true:
			var l: int = 2 * p + 1
			var r: int = l + 1
			var m: int = p
			if l < n and _less(l, m):
				m = l
			if r < n and _less(r, m):
				m = r
			if m == p:
				break
			_swap(p, m)
			p = m
		return top


static func _quantile(sorted: PackedFloat32Array, q: float) -> float:
	var pos: float = clampf(q, 0.0, 1.0) * (sorted.size() - 1)
	var lo: int = int(floor(pos))
	var hi: int = mini(lo + 1, sorted.size() - 1)
	return lerpf(sorted[lo], sorted[hi], pos - lo)
