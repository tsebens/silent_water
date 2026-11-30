class_name BiomeMap
extends RefCounted
## Stage: blended biome weights per cell, on the 10 m grid. Biomes are [BiomeDef]s found by scanning a folder; the
## code names none of them. A cell's weight for a biome is zero unless every limit of the def holds (depth, landform,
## slope, sediment, vent distance). Inside the limits it ramps from 0.2 at the edge to 1 a ramp width further in, with
## the ramp position jittered by seeded noise so borders interleave. Weight is that membership times
## [constant PRIORITY_BASE] to the power of the priority, then normalised so the biomes of a cell sum to 1. A cell no
## biome claims takes the lowest-priority one whole, so every cell has at least one biome.
##
## Static and deterministic: maps and defs and a seed in, a [BiomeMap.Result] out; no scene tree.

const DEFAULT_DIR: String = "res://assets/biomes"
const PRIORITY_BASE: float = 4.0
## Membership at the very edge of a limit.
const EDGE_FLOOR: float = 0.2
## How far the noise moves the ramp position (fraction of a ramp).
const JITTER: float = 0.5
const NOISE_WAVELENGTH_M: float = 60.0


class Result:
	extends RefCounted
	## Biome ids, in the order of the weight slots.
	var ids: Array[StringName] = []
	## [member nx] * [member nz] * ids.size() floats, cell-major: index = cell * ids.size() + slot.
	var weights: PackedFloat32Array = PackedFloat32Array()
	var nx: int = 0
	var nz: int = 0
	var log: PackedStringArray = PackedStringArray()
	var elapsed_ms: int = 0

	func weight_at(i: int, j: int, slot: int) -> float:
		return weights[(j * nx + i) * ids.size() + slot]

	func weight_of(i: int, j: int, id: StringName) -> float:
		var s: int = ids.find(id)
		return 0.0 if s < 0 else weight_at(i, j, s)

	## The slot with the largest weight at a cell (the first on a tie).
	func dominant_slot(i: int, j: int) -> int:
		var best: int = 0
		var bw: float = -1.0
		for s: int in range(ids.size()):
			var w: float = weight_at(i, j, s)
			if w > bw:
				bw = w
				best = s
		return best

	func dominant(i: int, j: int) -> StringName:
		return ids[dominant_slot(i, j)]

	## How many biomes have weight at a cell.
	func count_at(i: int, j: int) -> int:
		var n: int = 0
		for s: int in range(ids.size()):
			if weight_at(i, j, s) > 0.0:
				n += 1
		return n


## Every [BiomeDef] under [param dir], sorted by id.
static func load_defs(dir: String = DEFAULT_DIR) -> Array[BiomeDef]:
	var out: Array[BiomeDef] = []
	_scan(dir, out)
	out.sort_custom(func(a: BiomeDef, b: BiomeDef) -> bool: return String(a.id) < String(b.id))
	return out


static func _scan(dir: String, out: Array[BiomeDef]) -> void:
	var da: DirAccess = DirAccess.open(dir)
	if da == null:
		return
	for sub: String in da.get_directories():
		_scan(dir.path_join(sub), out)
	for f: String in da.get_files():
		# Exported builds list resources as "<name>.remap".
		var name: String = f.trim_suffix(".remap")
		if not (name.ends_with(".tres") or name.ends_with(".res")):
			continue
		var res: Resource = ResourceLoader.load(dir.path_join(name))
		if res is BiomeDef:
			out.append(res)


## [param vent_distance] may be null (no vents: infinitely far). [param classes] is [LandformClasses] ids per cell;
## it may be empty, which skips the landform limits.
static func run(height: TerrainGrid, sediment: TerrainGrid, vent_distance: TerrainGrid, classes: PackedByteArray,
		defs: Array[BiomeDef], seed_value: int) -> Result:
	var t0: int = Time.get_ticks_msec()
	var res: Result = Result.new()
	res.nx = height.nx
	res.nz = height.nz
	var n: int = defs.size()
	for d: BiomeDef in defs:
		res.ids.append(d.id)
	if n == 0:
		res.log.append("biomes: no definitions found")
		return res
	var cells: int = height.size()
	res.weights.resize(cells * n)
	var jitter: TerrainNoise = TerrainNoise.new(seed_value ^ 0x62696f6d, NOISE_WAVELENGTH_M, 3)
	var fallback: int = 0
	for s: int in range(n):
		if defs[s].priority < defs[fallback].priority:
			fallback = s
	var allowed: Array[PackedByteArray] = []
	for d: BiomeDef in defs:
		var mask: PackedByteArray = PackedByteArray()
		mask.resize(LandformClasses.COUNT)
		for c: int in range(LandformClasses.COUNT):
			mask[c] = 1 if (d.landforms.is_empty() or d.landforms.has(LandformClasses.NAMES[c])) else 0
		allowed.append(mask)
	var has_classes: bool = classes.size() == cells
	var totals: PackedFloat64Array = PackedFloat64Array()
	totals.resize(n)
	var scale: PackedFloat32Array = PackedFloat32Array()
	for d: BiomeDef in defs:
		scale.append(pow(PRIORITY_BASE, d.priority - defs[fallback].priority))
	for j: int in range(height.nz):
		for i: int in range(height.nx):
			var cell: int = j * height.nx + i
			var depth: float = -height.data[cell]
			var slope: float = slope_deg(height, i, j)
			var sed: float = sediment.data[cell] if sediment != null else 0.0
			var vent: float = vent_distance.data[cell] if vent_distance != null else INF
			var cls: int = classes[cell] if has_classes else -1
			var jit: float = jitter.fbm(height.x_of(i), height.z_of(j)) * JITTER
			var sum: float = 0.0
			var base: int = cell * n
			for s: int in range(n):
				var d: BiomeDef = defs[s]
				var m: float = 1.0
				if has_classes and allowed[s][cls] == 0:
					m = 0.0
				m = minf(m, _band(depth, d.depth_min, d.depth_max, d.depth_ramp_m, jit))
				m = minf(m, _band(slope, d.slope_min, d.slope_max, d.slope_ramp_deg, jit))
				m = minf(m, _band(sed, d.sediment_min, d.sediment_max, d.sediment_ramp_m, jit))
				m = minf(m, _near(vent, d.vent_distance_max, d.vent_ramp_m, jit))
				var w: float = m * scale[s]
				res.weights[base + s] = w
				sum += w
			if sum <= 0.0:
				for s: int in range(n):
					res.weights[base + s] = 1.0 if s == fallback else 0.0
			else:
				for s: int in range(n):
					res.weights[base + s] /= sum
			for s: int in range(n):
				totals[s] += res.weights[base + s]
	var parts: PackedStringArray = PackedStringArray()
	for s: int in range(n):
		parts.append("%s %.1f%%" % [defs[s].id, 100.0 * totals[s] / cells])
	res.elapsed_ms = Time.get_ticks_msec() - t0
	res.log.append("biomes: %s, %d ms" % [", ".join(parts), res.elapsed_ms])
	return res


## 0 outside [lo, hi]; inside, EDGE_FLOOR at an edge rising to 1 a ramp width in (the position moved by [param jit]).
static func _band(x: float, lo: float, hi: float, ramp: float, jit: float) -> float:
	if x < lo or x > hi:
		return 0.0
	var edge: float = INF
	if lo > -1.0e8:
		edge = x - lo
	if hi < 1.0e8:
		edge = minf(edge, hi - x)
	if is_inf(edge):
		return 1.0
	var t: float = clampf(edge / maxf(ramp, 0.0001) + jit, 0.0, 1.0)
	return EDGE_FLOOR + (1.0 - EDGE_FLOOR) * t


## Membership for "within [param max_m] of a vent"; 1 when the biome has no vent limit.
static func _near(dist: float, max_m: float, ramp: float, jit: float) -> float:
	if max_m >= 1.0e8:
		return 1.0
	if dist > max_m:
		return 0.0
	var t: float = clampf((max_m - dist) / maxf(ramp, 0.0001) + jit, 0.0, 1.0)
	return EDGE_FLOOR + (1.0 - EDGE_FLOOR) * t


## Ground slope at a cell in degrees, by central differences (one-sided at the border).
static func slope_deg(height: TerrainGrid, i: int, j: int) -> float:
	var i0: int = maxi(i - 1, 0)
	var i1: int = mini(i + 1, height.nx - 1)
	var j0: int = maxi(j - 1, 0)
	var j1: int = mini(j + 1, height.nz - 1)
	var dx: float = (height.get_cell(i1, j) - height.get_cell(i0, j)) / maxf((i1 - i0) * height.cell_m, 0.0001)
	var dz: float = (height.get_cell(i, j1) - height.get_cell(i, j0)) / maxf((j1 - j0) * height.cell_m, 0.0001)
	return rad_to_deg(atan(sqrt(dx * dx + dz * dz)))
