class_name TerrainFeatures
extends RefCounted
## Stage 4, the feature fields, on the 10 m grid: metres to the nearest cliff, vent, cave and chasm (INF where the
## map has none). Placement can be pulled toward them without the terrain knowing what a station is. A port of
## tools/terrain_sketch/terrain_sketch/features.py.
##
## - cliff: a rim is a cell with a drop of at least [member FeatureRules.cliff_drop_m] within
##   [member FeatureRules.cliff_run_m]. A cell only counts rims that start less than
##   [member FeatureRules.cliff_climb_m] above it, so the foot of a cliff ignores the cliff above it.
## - vent: 3 to 6 points on deep ground near faults and chasm lines, at least 220 m apart.
## - cave: none yet, an all-INF field.
## - chasm: zero on the footprint of a chasm or tributary, distance to it elsewhere.
##
## Static and self-contained: Resources, a height grid and the landform list in; a [TerrainFeatures.Result] out.
## Same seed and inputs give the same fields.

const BIG: float = 1.0e18

class Result:
	extends RefCounted
	## Feature name (&"cliff", &"vent", &"cave", &"chasm") to a grid of metres.
	var fields: Dictionary = {}
	## One byte per cell: 1 where the cell is a cliff rim.
	var rims: PackedByteArray = PackedByteArray()
	## Vents as (x, z, y) in world metres.
	var vents: Array[Vector3] = []
	var log: PackedStringArray = PackedStringArray()
	var elapsed_ms: int = 0

	func get_field(name: StringName) -> TerrainGrid:
		return fields[name]


## Run the stage on the eroded height and the landforms that shaped it.
static func run(height: TerrainGrid, forms: Array[TerrainLandforms.Form], preset: MapPreset, rules: TerrainRules,
		seed_value: int) -> Result:
	var t0: int = Time.get_ticks_msec()
	var fr: FeatureRules = rules.feature
	var res: Result = Result.new()
	var t: int = Time.get_ticks_msec()
	res.rims = cliff_rims(height, fr)
	var n_rims: int = 0
	for b: int in res.rims:
		n_rims += b
	res.fields[&"cliff"] = cliff_distance(height, res.rims, fr)
	res.log.append("cliff: %d rim cells, %d ms" % [n_rims, Time.get_ticks_msec() - t])

	t = Time.get_ticks_msec()
	res.vents = place_vents(height, forms, fr, seed_value)
	res.fields[&"vent"] = point_distance(height, res.vents)
	res.log.append("vent: %d placed, %d ms" % [res.vents.size(), Time.get_ticks_msec() - t])

	res.fields[&"cave"] = TerrainGrid.create(height.nx, height.nz, height.cell_m, INF)
	res.log.append("cave: none (all-infinite field)")

	t = Time.get_ticks_msec()
	res.fields[&"chasm"] = chasm_distance(height, forms, fr)
	res.log.append("chasm: %d ms" % (Time.get_ticks_msec() - t))
	res.elapsed_ms = Time.get_ticks_msec() - t0
	res.log.append("features: %d ms" % res.elapsed_ms)
	return res


## One byte per cell: 1 where the drop to the lowest cell within the run disc is at least the cliff drop.
static func cliff_rims(height: TerrainGrid, fr: FeatureRules) -> PackedByteArray:
	var nx: int = height.nx
	var nz: int = height.nz
	var r: int = maxi(int(round(fr.cliff_run_m / height.cell_m)), 1)
	var offs: Array[Vector2i] = []
	for dj: int in range(-r, r + 1):
		for di: int in range(-r, r + 1):
			if di * di + dj * dj <= r * r and (di != 0 or dj != 0):
				offs.append(Vector2i(di, dj))
	var out: PackedByteArray = PackedByteArray()
	out.resize(nx * nz)
	var d: PackedFloat32Array = height.data
	for j: int in range(nz):
		for i: int in range(nx):
			var y: float = d[j * nx + i]
			var lo: float = y
			for o: Vector2i in offs:
				var ii: int = i + o.x
				var jj: int = j + o.y
				if ii < 0 or jj < 0 or ii >= nx or jj >= nz:
					continue
				lo = minf(lo, d[jj * nx + ii])
			if y - lo >= fr.cliff_drop_m:
				out[j * nx + i] = 1
	return out


## Banded distance transform: for each height band, the distance to the rims lower than the band's floor; each
## cell reads the band of its own height plus the climb limit.
static func cliff_distance(height: TerrainGrid, rims: PackedByteArray, fr: FeatureRules) -> TerrainGrid:
	var out: TerrainGrid = TerrainGrid.create(height.nx, height.nz, height.cell_m, INF)
	var n: int = height.size()
	var any: bool = false
	for b: int in rims:
		if b != 0:
			any = true
			break
	if not any:
		return out
	var d: PackedFloat32Array = height.data
	var lo: float = INF
	for v: float in d:
		lo = minf(lo, v)
	var band: float = maxf(fr.cliff_band_m, 0.01)
	var k_cell: PackedInt32Array = PackedInt32Array()
	k_cell.resize(n)
	var bands: Dictionary = {}
	for q: int in range(n):
		var k: int = int(floor((d[q] + fr.cliff_climb_m - lo) / band))
		k_cell[q] = k
		bands[k] = true
	var ks: Array = bands.keys()
	ks.sort()
	var last_allowed: int = -1
	var dist: PackedFloat32Array = PackedFloat32Array()
	var mask: PackedByteArray = PackedByteArray()
	mask.resize(n)
	var cell: float = height.cell_m
	for k: int in ks:
		var cutoff: float = lo + k * band
		var count: int = 0
		for q: int in range(n):
			var ok: bool = rims[q] != 0 and d[q] < cutoff
			mask[q] = 1 if ok else 0
			count += 1 if ok else 0
		if count == 0:
			continue
		# The allowed set only grows with k; an unchanged set has an unchanged transform.
		if count != last_allowed:
			dist = distance_cells(mask, height.nx, height.nz)
			last_allowed = count
		for q: int in range(n):
			if k_cell[q] == k:
				out.data[q] = dist[q] * cell
	return out


## Vents (x, z, y): random cells on deep ground within [member FeatureRules.vent_near_m] of a fault or chasm
## line, at least [member FeatureRules.vent_spacing_m] apart.
static func place_vents(height: TerrainGrid, forms: Array[TerrainLandforms.Form], fr: FeatureRules,
		seed_value: int) -> Array[Vector3]:
	var vents: Array[Vector3] = []
	var near: PackedByteArray = line_mask(height, forms, [&"scarp", &"chasm", &"tributary"], fr.vent_near_m, 0.0)
	var threshold: float = _quantile(height.data, fr.vent_deep_frac)
	var cands: PackedInt32Array = PackedInt32Array()
	for q: int in range(height.size()):
		if near[q] != 0 and height.data[q] <= threshold:
			cands.append(q)
	if cands.is_empty():
		return vents
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 6271 + 4111
	var want: int = rng.randi_range(fr.vent_count.x, fr.vent_count.y)
	# Partial Fisher-Yates: draw candidates in a random order without copying a permutation of the lot.
	var left: int = cands.size()
	while left > 0 and vents.size() < want:
		var pick: int = rng.randi_range(0, left - 1)
		var q: int = cands[pick]
		cands[pick] = cands[left - 1]
		left -= 1
		var w: Vector2 = height.cell_to_world(q % height.nx, q / height.nx)
		var ok: bool = true
		for v: Vector3 in vents:
			if Vector2(v.x, v.y).distance_to(w) < fr.vent_spacing_m:
				ok = false
				break
		if ok:
			vents.append(Vector3(w.x, w.y, height.data[q]))
	return vents


## Metres to the nearest of [param vents] (x, z, y), INF with none.
static func point_distance(height: TerrainGrid, vents: Array[Vector3]) -> TerrainGrid:
	var out: TerrainGrid = TerrainGrid.create(height.nx, height.nz, height.cell_m, INF)
	for v: Vector3 in vents:
		for j: int in range(height.nz):
			var dz: float = height.z_of(j) - v.y
			for i: int in range(height.nx):
				var dx: float = height.x_of(i) - v.x
				var dd: float = sqrt(dx * dx + dz * dz)
				var q: int = j * height.nx + i
				if dd < out.data[q]:
					out.data[q] = dd
	return out


## Distance to the footprint of every chasm and tributary: zero within [member FeatureRules.chasm_footprint_frac]
## of its half-width from the centreline.
static func chasm_distance(height: TerrainGrid, forms: Array[TerrainLandforms.Form], fr: FeatureRules) -> TerrainGrid:
	var out: TerrainGrid = TerrainGrid.create(height.nx, height.nz, height.cell_m, INF)
	var mask: PackedByteArray = line_mask(height, forms, [&"chasm", &"tributary"], 0.0, fr.chasm_footprint_frac)
	var any: bool = false
	for b: int in mask:
		if b != 0:
			any = true
			break
	if not any:
		return out
	var dist: PackedFloat32Array = distance_cells(mask, height.nx, height.nz)
	for q: int in range(dist.size()):
		out.data[q] = dist[q] * height.cell_m
	return out


## Cells within (reach_m + size_frac x the form's size) of a polyline of any of the given kinds.
static func line_mask(height: TerrainGrid, forms: Array[TerrainLandforms.Form], kinds: Array, reach_m: float,
		size_frac: float) -> PackedByteArray:
	var nx: int = height.nx
	var nz: int = height.nz
	var cell: float = height.cell_m
	var out: PackedByteArray = PackedByteArray()
	out.resize(nx * nz)
	for f: TerrainLandforms.Form in forms:
		if not kinds.has(f.kind) or f.pts.size() < 2:
			continue
		var reach: float = reach_m + size_frac * f.size
		for s: int in range(f.pts.size() - 1):
			var a: Vector2 = f.pts[s]
			var b: Vector2 = f.pts[s + 1]
			var i0: int = maxi(int(floor((minf(a.x, b.x) - reach + height.width_m() / 2.0) / cell)), 0)
			var i1: int = mini(int(ceil((maxf(a.x, b.x) + reach + height.width_m() / 2.0) / cell)), nx - 1)
			var j0: int = maxi(int(floor((minf(a.y, b.y) - reach + height.length_m() / 2.0) / cell)), 0)
			var j1: int = mini(int(ceil((maxf(a.y, b.y) + reach + height.length_m() / 2.0) / cell)), nz - 1)
			var ab: Vector2 = b - a
			var len2: float = maxf(ab.length_squared(), 1.0e-9)
			for j: int in range(j0, j1 + 1):
				for i: int in range(i0, i1 + 1):
					var p: Vector2 = height.cell_to_world(i, j)
					var u: float = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
					if p.distance_to(a + ab * u) <= reach:
						out[j * nx + i] = 1
	return out


## Euclidean distance (in cells) from every cell to the nearest cell whose mask byte is non-zero; INF with none.
## The exact two-pass transform of Felzenszwalb and Huttenlocher.
static func distance_cells(mask: PackedByteArray, nx: int, nz: int) -> PackedFloat32Array:
	var n: int = nx * nz
	var sq: PackedFloat64Array = PackedFloat64Array()
	sq.resize(n)
	for q: int in range(n):
		sq[q] = 0.0 if mask[q] != 0 else BIG
	var m: int = maxi(nx, nz)
	var f: PackedFloat64Array = PackedFloat64Array()
	f.resize(m)
	var out1: PackedFloat64Array = PackedFloat64Array()
	out1.resize(m)
	var v: PackedInt32Array = PackedInt32Array()
	v.resize(m)
	var z: PackedFloat64Array = PackedFloat64Array()
	z.resize(m + 1)
	for i: int in range(nx):
		for j: int in range(nz):
			f[j] = sq[j * nx + i]
		_edt_1d(f, nz, out1, v, z)
		for j: int in range(nz):
			sq[j * nx + i] = out1[j]
	for j: int in range(nz):
		for i: int in range(nx):
			f[i] = sq[j * nx + i]
		_edt_1d(f, nx, out1, v, z)
		for i: int in range(nx):
			sq[j * nx + i] = out1[i]
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	for q: int in range(n):
		out[q] = INF if sq[q] >= BIG * 0.5 else sqrt(sq[q])
	return out


static func _edt_1d(f: PackedFloat64Array, n: int, d: PackedFloat64Array, v: PackedInt32Array, z: PackedFloat64Array) -> void:
	var k: int = 0
	v[0] = 0
	z[0] = -BIG * 4.0
	z[1] = BIG * 4.0
	for q: int in range(1, n):
		var s: float = 0.0
		while true:
			var p: int = v[k]
			s = ((f[q] + float(q) * q) - (f[p] + float(p) * p)) / (2.0 * q - 2.0 * p)
			if s <= z[k] and k > 0:
				k -= 1
			else:
				break
		if s <= z[k]:
			# k == 0 and the new parabola dominates everywhere to the left.
			v[0] = q
			z[0] = -BIG * 4.0
			z[1] = BIG * 4.0
			continue
		k += 1
		v[k] = q
		z[k] = s
		z[k + 1] = BIG * 4.0
	k = 0
	for q: int in range(n):
		while z[k + 1] < q:
			k += 1
		var p: int = v[k]
		d[q] = float(q - p) * (q - p) + f[p]


static func _quantile(values: PackedFloat32Array, q: float) -> float:
	var s: PackedFloat32Array = values.duplicate()
	s.sort()
	if s.is_empty():
		return 0.0
	var pos: float = clampf(q, 0.0, 1.0) * (s.size() - 1)
	var lo: int = int(floor(pos))
	var hi: int = mini(lo + 1, s.size() - 1)
	return lerpf(s[lo], s[hi], pos - lo)
