class_name TerrainLandforms
extends RefCounted
## Stage 1, the macro shape, on the 10 m grid: a base field whose flats come from the station list (interval
## stabbing), fault scarps, a seamount or two, chasms with tributaries and collapse pits, pressed in with smooth
## min/max. A port of tools/terrain_sketch/terrain_sketch/landforms.py and stations.terrace_bands.
##
## Static and self-contained: it takes Resources and a sub-seed, touches no autoload and no scene tree, and
## returns a [TerrainLandforms.Result] (so it can run from an EditorScript or a worker thread). Same seed and
## inputs give the same heights. Noise is FastNoiseLite via [TerrainNoise] (Perlin, normalised); its "ridged"
## output is remapped to the prototype's [0, 1].

## One landform that was pressed into the field, kept for the later stages (feature fields, placement, logs).
class Form:
	extends RefCounted
	## &"scarp", &"seamount", &"bank", &"chasm", &"tributary" or &"pit".
	var kind: StringName = &""
	## One point (centre) or the polyline, world x, z.
	var pts: PackedVector2Array = PackedVector2Array()
	## Radius or half-width (m).
	var size: float = 0.0
	## Depth (chasm, pit), height (seamount) or step (scarp), metres.
	var amount: float = 0.0


class Result:
	extends RefCounted
	var height: TerrainGrid = null
	var forms: Array[Form] = []
	## Flat depth bands (deep, shallow) derived from the station list.
	var bands: Array[Vector2] = []
	## 1 where a bank was raised: the shallow clamp is skipped there.
	var bank_mask: PackedByteArray = PackedByteArray()
	var log: PackedStringArray = PackedStringArray()
	var elapsed_ms: int = 0


## Depth bands for the base field's flats, from the station list. Interval stabbing: walk the bands by their
## shallow end and open a flat whenever a band is not yet served; the result is the fewest flats such that every
## station's band contains one. Each flat's band is the overlap of the bands it serves, trimmed to the middle
## 60%. With no stations, three flats spread through the preset's range. Bands are (deep, shallow).
static func terrace_bands(stations: StationList, preset: MapPreset, max_levels: int = 5) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var deep: float = preset.depth_deep
	var shallow: float = preset.depth_shallow
	var seen: Dictionary = {}
	var bands: Array[Vector2] = []
	if stations != null:
		for s: StationEntry in stations.stations:
			if s != null and s.is_valid() and not seen.has(s.depth_band):
				seen[s.depth_band] = true
				bands.append(s.depth_band)
	if bands.is_empty():
		var third: float = (shallow - deep) / 3.0
		for k: int in range(3):
			out.append(Vector2(deep + third * (k + 0.3), deep + third * (k + 0.7)))
		return out
	bands.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	var groups: Array[Array] = []
	var stab: float = INF
	for b: Vector2 in bands:
		if not groups.is_empty() and b.x <= stab and stab <= b.y:
			groups[groups.size() - 1].append(b)
			continue
		stab = b.y
		groups.append([b])
	for g: Array in groups:
		var lo: float = -INF
		var hi: float = INF
		for b: Vector2 in g:
			lo = maxf(lo, b.x)
			hi = minf(hi, b.y)
		var mid: float = (lo + hi) / 2.0
		var half: float = (hi - lo) / 2.0 * 0.6
		out.append(Vector2(maxf(mid - half, deep), minf(mid + half, shallow)))
	if out.size() > max_levels:
		out.resize(max_levels)
	return out


## Build the macro height field. [param seed_value] is the terrain sub-seed.
static func build(preset: MapPreset, rules: TerrainRules, stations: StationList, seed_value: int) -> Result:
	var t0: int = Time.get_ticks_msec()
	var res: Result = Result.new()
	var lr: LandformRules = rules.landform
	var nx: int = preset.nx()
	var nz: int = preset.nz()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 7919 + 17
	res.bands = terrace_bands(stations, preset)
	var span: float = preset.span_m()
	var area_km2: float = preset.width_m * preset.length_m / 1.0e6

	# Scarps first, as offsets in level units: they decide which blocks sit a level up or down.
	var u_off: PackedFloat32Array = PackedFloat32Array()
	u_off.resize(nx * nz)
	var marks: PackedStringArray = PackedStringArray()
	var n_scarps: int = rng.randi_range(lr.scarp_count.x, lr.scarp_count.y)
	for i: int in range(n_scarps):
		var pts: PackedVector2Array = _random_walk(rng, preset, lr, 6, _pick_start(rng, preset, lr.edge_margin_m),
				rng.randf_range(0.0, TAU), lr.scarp_segment_m, 0.35)
		var step: float = rng.randf_range(lr.scarp_step_range.x, lr.scarp_step_range.y) * (1.0 if rng.randf() < 0.5 else -1.0)
		_add_scarp(u_off, preset, pts, lr.scarp_blend_m, seed_value + 300 + i, step)
		res.forms.append(_form(&"scarp", pts, lr.scarp_blend_m, step * span))
	marks.append("scarps %d" % (Time.get_ticks_msec() - t0))
	var h: PackedFloat32Array = _base_field(preset, lr, res.bands, seed_value, u_off, rng)
	# With a shallow terrace, the base field may rise past the preset's shallow limit; the forms pressed up on
	# top of it (seamounts) still stop at that limit.
	var base: PackedFloat32Array = h.duplicate() if lr.shallow_terrace_share > 0.0 else PackedFloat32Array()

	marks.append("base %d" % (Time.get_ticks_msec() - t0))
	# Seamounts.
	var n_sea: int = rng.randi_range(lr.seamount_count.x, lr.seamount_count.y)
	for i: int in range(n_sea):
		var c: Vector2 = _pick_start(rng, preset, lr.edge_margin_m + 100.0)
		var radius: float = rng.randf_range(lr.seamount_radius_m.x, lr.seamount_radius_m.y)
		var height: float = rng.randf_range(lr.seamount_height_frac.x, lr.seamount_height_frac.y) * span
		_seamount(h, preset, lr, c, radius, height, seed_value + 400 + i)
		res.forms.append(_form(&"seamount", PackedVector2Array([c]), radius, height))

	marks.append("seamounts %d" % (Time.get_ticks_msec() - t0))
	# Chasms, each with tributaries joining it.
	var n_chasm: int = 1 + (1 if area_km2 > lr.second_chasm_area_km2 else 0)
	for i: int in range(n_chasm):
		var pts: PackedVector2Array = _random_walk(rng, preset, lr, 7, _pick_start(rng, preset, lr.edge_margin_m),
				rng.randf_range(0.0, TAU), lr.chasm_segment_m, 0.4)
		var hw: float = rng.randf_range(lr.chasm_half_width_m.x, lr.chasm_half_width_m.y)
		var depth: float = rng.randf_range(lr.chasm_depth_frac.x, lr.chasm_depth_frac.y) * span
		_chasm(h, preset, lr, pts, hw, depth, seed_value + 500 + i, 0.15)
		res.forms.append(_form(&"chasm", pts, hw, depth))
		var n_trib: int = rng.randi_range(lr.tributary_count.x, lr.tributary_count.y)
		for j: int in range(n_trib):
			var k: int = rng.randi_range(pts.size() / 4, pts.size() - pts.size() / 4 - 1)
			var prev: Vector2 = pts[maxi(k - 1, 0)]
			var heading: float = atan2(pts[k].y - prev.y, pts[k].x - prev.x) \
					+ (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(0.9, 1.6)
			var walk: PackedVector2Array = _random_walk(rng, preset, lr, 4, pts[k], heading, 260.0, 0.4)
			var tpts: PackedVector2Array = PackedVector2Array()
			for m: int in range(walk.size() - 1, -1, -1):
				tpts.append(walk[m])   # runs toward the junction
			_chasm(h, preset, lr, tpts, hw * lr.tributary_width_scale, depth * lr.tributary_depth_scale,
					seed_value + 550 + 10 * i + j, 0.3)
			res.forms.append(_form(&"tributary", tpts, hw * lr.tributary_width_scale, depth * lr.tributary_depth_scale))

	marks.append("chasms %d" % (Time.get_ticks_msec() - t0))
	# Collapse pits.
	var n_pits: int = rng.randi_range(lr.pit_count.x, lr.pit_count.y)
	for i: int in range(n_pits):
		var c: Vector2 = _pick_start(rng, preset, lr.edge_margin_m + 50.0)
		var radius: float = rng.randf_range(lr.pit_radius_m.x, lr.pit_radius_m.y)
		var depth: float = rng.randf_range(lr.pit_depth_frac.x, lr.pit_depth_frac.y) * span
		var ellipse: float = rng.randf_range(0.6, 1.0)
		var angle: float = rng.randf_range(0.0, PI)
		_pit(h, preset, lr, c, radius, depth, seed_value + 600 + i, ellipse, angle)
		res.forms.append(_form(&"pit", PackedVector2Array([c]), radius, depth))

	marks.append("pits %d" % (Time.get_ticks_msec() - t0))
	# Shallow banks, from their own stream so a count of 0 leaves everything else bit-identical.
	var mask: PackedByteArray = PackedByteArray()
	mask.resize(nx * nz)
	var brng: RandomNumberGenerator = RandomNumberGenerator.new()
	brng.seed = seed_value * 7919 + 4243
	var n_bank: int = brng.randi_range(lr.bank_count.x, lr.bank_count.y) if lr.bank_count.y > 0 else 0
	for i: int in range(n_bank):
		var radius: float = brng.randf_range(lr.bank_radius_m.x, lr.bank_radius_m.y)
		var c: Vector2 = _pick_start(brng, preset, lr.edge_margin_m + radius * 1.3)
		var top_depth: float = brng.randf_range(lr.bank_top_depth_m.x, lr.bank_top_depth_m.y)
		_bank(h, mask, preset, lr, c, radius, -top_depth, seed_value + 700 + i)
		res.forms.append(_form(&"bank", PackedVector2Array([c]), radius, top_depth))
	res.bank_mask = mask
	marks.append("banks %d" % (Time.get_ticks_msec() - t0))
	# Keep inside the promised range: soft clamp.
	var lo: float = INF
	var hi: float = -INF
	var kb: float = lr.clamp_blend_m
	for idx: int in range(h.size()):
		var v: float = _smax(h[idx], preset.depth_deep, kb)
		if mask[idx] == 0:
			var cap: float = preset.depth_shallow
			if not base.is_empty():
				cap = clampf(base[idx] + kb, preset.depth_shallow, -lr.shallow_ceiling_m)
			v = _smin(v, cap, kb)
		h[idx] = v
		lo = minf(lo, v)
		hi = maxf(hi, v)
	res.height = TerrainGrid.create(nx, nz, preset.cell_m)
	res.height.data = h
	res.elapsed_ms = Time.get_ticks_msec() - t0
	res.log.append("landforms: %d forms, bands %s, y %.0f..%.0f, %d ms" % [res.forms.size(), str(res.bands), lo, hi, res.elapsed_ms])
	res.log.append("  cumulative ms: " + ", ".join(marks))
	return res


# --- helpers ---------------------------------------------------------------------------------------------

static func _form(kind: StringName, pts: PackedVector2Array, size: float, amount: float) -> Form:
	var f: Form = Form.new()
	f.kind = kind
	f.pts = pts
	f.size = size
	f.amount = amount
	return f


static func _smin(a: float, b: float, k: float) -> float:
	var t: float = clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return b + (a - b) * t - k * t * (1.0 - t)


static func _smax(a: float, b: float, k: float) -> float:
	return -_smin(-a, -b, k)


static func _smoothstep(e0: float, e1: float, x: float) -> float:
	var t: float = clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _pick_start(rng: RandomNumberGenerator, preset: MapPreset, margin: float) -> Vector2:
	return Vector2(rng.randf_range(-preset.width_m / 2.0 + margin, preset.width_m / 2.0 - margin),
			rng.randf_range(-preset.length_m / 2.0 + margin, preset.length_m / 2.0 - margin))


static func _catmull_rom(pts: PackedVector2Array, per_segment: int = 8) -> PackedVector2Array:
	if pts.size() < 3:
		return pts
	var p: PackedVector2Array = PackedVector2Array([pts[0]])
	p.append_array(pts)
	p.append(pts[pts.size() - 1])
	var out: PackedVector2Array = PackedVector2Array()
	for i: int in range(1, p.size() - 2):
		var p0: Vector2 = p[i - 1]
		var p1: Vector2 = p[i]
		var p2: Vector2 = p[i + 1]
		var p3: Vector2 = p[i + 2]
		for k: int in range(per_segment):
			var s: float = float(k) / per_segment
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * s + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * s * s
					+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * s * s * s))
	out.append(p[p.size() - 2])
	return out


## A meandering smooth curve that stays inside the map.
static func _random_walk(rng: RandomNumberGenerator, preset: MapPreset, _lr: LandformRules, n: int, start: Vector2,
		heading_in: float, step: float, wiggle: float) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array([start])
	var p: Vector2 = start
	var heading: float = heading_in
	var hw: float = preset.width_m / 2.0 - 80.0
	var hl: float = preset.length_m / 2.0 - 80.0
	for _k: int in range(n - 1):
		heading += rng.randfn(0.0, wiggle)
		p = p + step * Vector2(cos(heading), sin(heading))
		if absf(p.x) > hw or absf(p.y) > hl:
			heading = atan2(-p.y, -p.x) + rng.randfn(0.0, 0.3)
			p = Vector2(clampf(p.x, -hw, hw), clampf(p.y, -hl, hl))
		pts.append(p)
	return _catmull_rom(pts)


## Index window (i0, j0, i1, j1 inclusive) of the cells within [param margin] metres of a world rectangle.
static func _window(preset: MapPreset, lo: Vector2, hi: Vector2, margin: float) -> Rect2i:
	var nx: int = preset.nx()
	var nz: int = preset.nz()
	var i0: int = clampi(int(floor((lo.x - margin + preset.width_m / 2.0) / preset.cell_m)), 0, nx - 1)
	var i1: int = clampi(int(ceil((hi.x + margin + preset.width_m / 2.0) / preset.cell_m)), 0, nx - 1)
	var j0: int = clampi(int(floor((lo.y - margin + preset.length_m / 2.0) / preset.cell_m)), 0, nz - 1)
	var j1: int = clampi(int(ceil((hi.y + margin + preset.length_m / 2.0) / preset.cell_m)), 0, nz - 1)
	return Rect2i(i0, j0, i1 - i0 + 1, j1 - j0 + 1)


static func _bounds(pts: PackedVector2Array) -> Array[Vector2]:
	var lo: Vector2 = pts[0]
	var hi: Vector2 = pts[0]
	for p: Vector2 in pts:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	return [lo, hi]


## A polyline prepared for repeated nearest-point queries.
class Poly:
	extends RefCounted
	var ax: PackedFloat32Array = PackedFloat32Array()
	var az: PackedFloat32Array = PackedFloat32Array()
	var dx: PackedFloat32Array = PackedFloat32Array()
	var dz: PackedFloat32Array = PackedFloat32Array()
	var ll: PackedFloat32Array = PackedFloat32Array()
	var seg_len: PackedFloat32Array = PackedFloat32Array()
	var cum: PackedFloat32Array = PackedFloat32Array()
	var total: float = 1.0
	var min_x: float = INF
	var max_x: float = -INF
	var min_z: float = INF
	var max_z: float = -INF
	# Nearest-point result of the last query.
	var d: float = 0.0
	var t: float = 0.0
	var side: float = 0.0

	func _init(pts: PackedVector2Array) -> void:
		var run: float = 0.0
		for p: Vector2 in pts:
			min_x = minf(min_x, p.x)
			max_x = maxf(max_x, p.x)
			min_z = minf(min_z, p.y)
			max_z = maxf(max_z, p.y)
		for i: int in range(pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var l: float = a.distance_to(b)
			if l == 0.0:
				continue
			ax.append(a.x)
			az.append(a.y)
			dx.append(b.x - a.x)
			dz.append(b.y - a.y)
			ll.append(l * l)
			seg_len.append(l)
			cum.append(run)
			run += l
		total = run if run > 0.0 else 1.0

	## Nearest point to (x, z) among the segments in [param list]: sets d, t (0..1 along) and side (+1 left of
	## travel). d is INF when the list is empty.
	func query(x: float, z: float, list: PackedInt32Array) -> void:
		var best: float = INF
		var best_t: float = 0.0
		var best_side: float = 0.0
		for s: int in list:
			var rx: float = x - ax[s]
			var rz: float = z - az[s]
			var u: float = clampf((rx * dx[s] + rz * dz[s]) / ll[s], 0.0, 1.0)
			var ex: float = rx - u * dx[s]
			var ez: float = rz - u * dz[s]
			var dd: float = ex * ex + ez * ez
			if dd < best:
				best = dd
				best_t = (cum[s] + u * seg_len[s]) / total
				var cross: float = dx[s] * rz - dz[s] * rx
				best_side = 1.0 if cross > 0.0 else (-1.0 if cross < 0.0 else 0.0)
		d = sqrt(best)
		t = best_t
		side = best_side

	func all_segments() -> PackedInt32Array:
		var out: PackedInt32Array = PackedInt32Array()
		for s: int in range(ax.size()):
			out.append(s)
		return out

	## Segments within [param reach] metres of a point.
	func near(x: float, z: float, reach: float) -> PackedInt32Array:
		var out: PackedInt32Array = PackedInt32Array()
		for s: int in range(ax.size()):
			var rx: float = x - ax[s]
			var rz: float = z - az[s]
			var u: float = clampf((rx * dx[s] + rz * dz[s]) / ll[s], 0.0, 1.0)
			var ex: float = rx - u * dx[s]
			var ez: float = rz - u * dz[s]
			if ex * ex + ez * ez <= reach * reach:
				out.append(s)
		return out


static func _fbm(seed_value: int, wavelength: float, octaves: int = 5, gain: float = 0.5) -> TerrainNoise:
	return TerrainNoise.new(seed_value, wavelength, octaves, gain)


## Domain warp of (x, z), amount in metres.
class Warp:
	extends RefCounted
	var nx_: TerrainNoise
	var nz_: TerrainNoise
	var amount: float

	func _init(seed_value: int, wavelength: float, p_amount: float) -> void:
		nx_ = TerrainNoise.new(seed_value + 7, wavelength, 3)
		nz_ = TerrainNoise.new(seed_value + 13, wavelength, 3)
		amount = p_amount

	func at(x: float, z: float) -> Vector2:
		return Vector2(x + nx_.fbm(x, z) * amount, z + nz_.fbm(x + 1000.0, z - 1000.0) * amount)


## A fault line's influence added into [param u_off], scaled by [param step]. The signed distance to the line
## and the fade at its ends are computed on a coarse lattice (every [constant SCARP_STRIDE] cells) and
## interpolated; the broken edge (noise) and the blend are per cell.
const SCARP_STRIDE: int = 3


static func _add_scarp(u_off: PackedFloat32Array, preset: MapPreset, pts: PackedVector2Array, blend: float,
		seed_value: int, step: float) -> void:
	var nx: int = preset.nx()
	var nz: int = preset.nz()
	var cx: int = (nx - 1) / SCARP_STRIDE + 2
	var cz: int = (nz - 1) / SCARP_STRIDE + 2
	var warp: Warp = Warp.new(seed_value + 1, 350.0, 90.0)
	var wob_noise: TerrainNoise = _fbm(seed_value, 150.0, 3)
	var poly: Poly = Poly.new(pts)
	var all: PackedInt32Array = poly.all_segments()
	var hw: float = preset.width_m / 2.0
	var hl: float = preset.length_m / 2.0
	var sd: PackedFloat32Array = PackedFloat32Array()
	var ends: PackedFloat32Array = PackedFloat32Array()
	sd.resize(cx * cz)
	ends.resize(cx * cz)
	for j: int in range(cz):
		for i: int in range(cx):
			var w: Vector2 = warp.at(-hw + i * SCARP_STRIDE * preset.cell_m, -hl + j * SCARP_STRIDE * preset.cell_m)
			poly.query(w.x, w.y, all)
			sd[j * cx + i] = poly.side * poly.d
			ends[j * cx + i] = _smoothstep(0.0, 0.12, poly.t) * (1.0 - _smoothstep(0.88, 1.0, poly.t))
	for j: int in range(nz):
		var z: float = -hl + j * preset.cell_m
		var fj: float = float(j) / SCARP_STRIDE
		var j0: int = int(fj)
		var tj: float = fj - j0
		for i: int in range(nx):
			var x: float = -hw + i * preset.cell_m
			var fi: float = float(i) / SCARP_STRIDE
			var i0: int = int(fi)
			var ti: float = fi - i0
			var k00: int = j0 * cx + i0
			var d0: float = lerpf(sd[k00], sd[k00 + 1], ti)
			var d1: float = lerpf(sd[k00 + cx], sd[k00 + cx + 1], ti)
			var e0: float = lerpf(ends[k00], ends[k00 + 1], ti)
			var e1: float = lerpf(ends[k00 + cx], ends[k00 + cx + 1], ti)
			var s: float = lerpf(d0, d1, tj) + wob_noise.fbm(x, z) * blend * 1.5
			u_off[j * nx + i] += _smoothstep(-blend, blend, s) * lerpf(e0, e1, tj) * step


static func _base_field(preset: MapPreset, lr: LandformRules, bands: Array[Vector2], seed_value: int,
		u_off: PackedFloat32Array, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var nx: int = preset.nx()
	var nz: int = preset.nz()
	var hw: float = preset.width_m / 2.0
	var hl: float = preset.length_m / 2.0
	var span: float = preset.span_m()
	var warp: Warp = Warp.new(seed_value + 1, lr.warp_wavelength_m, lr.warp_amount_m)
	var field: TerrainNoise = _fbm(seed_value + 2, lr.field_wavelength_m, lr.field_octaves, 0.5)
	var n: int = nx * nz
	var wxs: PackedFloat32Array = PackedFloat32Array()
	var wzs: PackedFloat32Array = PackedFloat32Array()
	var u: PackedFloat32Array = PackedFloat32Array()
	wxs.resize(n)
	wzs.resize(n)
	u.resize(n)
	for j: int in range(nz):
		var z: float = -hl + j * preset.cell_m
		for i: int in range(nx):
			var idx: int = j * nx + i
			var w: Vector2 = warp.at(-hw + i * preset.cell_m, z)
			wxs[idx] = w.x
			wzs[idx] = w.y
			u[idx] = clampf(field.fbm(w.x, w.y) * 0.5 + 0.5 + u_off[idx], 0.0, 1.0)
	# Natural shallows (prototype): bias the field with a grade and a headland, from their own random stream so
	# that leaving them off changes nothing.
	var srng: RandomNumberGenerator = RandomNumberGenerator.new()
	srng.seed = seed_value * 7919 + 5171
	var grade_dir: float = srng.randf_range(0.0, TAU)
	var grade: float = srng.randf_range(lr.grade_strength.x, lr.grade_strength.y)
	var head_edge: int = srng.randi_range(0, 3)
	var head_along: float = srng.randf_range(0.25, 0.75)
	var head_len: float = srng.randf_range(lr.headland_length_frac.x, lr.headland_length_frac.y) * minf(preset.width_m, preset.length_m)
	var head_hw: float = srng.randf_range(lr.headland_half_width_m.x, lr.headland_half_width_m.y)
	var head_turn: float = srng.randf_range(-0.5, 0.5)
	var shallow_y: float = -srng.randf_range(lr.shallow_terrace_depth_m.x, lr.shallow_terrace_depth_m.y)
	if grade > 0.0 or lr.headland_strength > 0.0:
		var reach: float = hw * absf(cos(grade_dir)) + hl * absf(sin(grade_dir))
		var root: Vector2 = Vector2(-hw + head_along * preset.width_m, -hl if head_edge == 0 else hl)
		if head_edge >= 2:
			root = Vector2(-hw if head_edge == 2 else hw, -hl + head_along * preset.length_m)
		var inward: Vector2 = (-root).normalized().rotated(head_turn)
		var tip: Vector2 = root + inward * head_len
		for j: int in range(nz):
			var z: float = -hl + j * preset.cell_m
			for i: int in range(nx):
				var idx: int = j * nx + i
				var x: float = -hw + i * preset.cell_m
				var b: float = 0.0
				if grade > 0.0:
					b += grade * 0.5 * (x * cos(grade_dir) + z * sin(grade_dir)) / reach
				if lr.headland_strength > 0.0:
					var p: Vector2 = Vector2(wxs[idx], wzs[idx])
					var along: float = clampf((p - root).dot(inward) / head_len, 0.0, 1.0)
					var d: float = p.distance_to(root.lerp(tip, along))
					# Wide at the root, narrowing toward the tip; a smooth shoulder either side.
					var half: float = head_hw * (1.0 - 0.55 * along)
					b += lr.headland_strength * (1.0 - _smoothstep(0.4 * half, 1.8 * half, d))
				# Not clamped: a strong grade would pile cells up at 1, the top step would sit on the pile and the
				# terrace would only half form. The steps are quantiles, so the field's range does not matter.
				u[idx] += b

	# Levels: one per band, each drawn inside its band; shares set the step positions as quantiles of the field.
	var levels: Array[float] = []
	for b: Vector2 in bands:
		levels.append((rng.randf_range(b.x, b.y) - preset.depth_deep) / span)
	levels.sort()
	var shares: Array[float] = _dirichlet(rng, levels.size(), lr.level_share_concentration)
	var sorted_u: PackedFloat32Array = u.duplicate()
	sorted_u.sort()
	var steps: Array[float] = []
	var cum: float = 0.0
	var terrace: float = lr.shallow_terrace_share
	for k: int in range(levels.size() - 1):
		cum += shares[k] * (1.0 - terrace)
		steps.append(_quantile(sorted_u, cum))
	var top_t: float = 1.0
	var ramp_k: int = -1
	var ramp_lo: float = 0.0
	if terrace > 0.0:
		# The shallow terrace: one more step above the others, holding exactly its share of the field.
		steps.append(_quantile(sorted_u, 1.0 - terrace))
		levels.append((shallow_y - preset.depth_deep) / span)
		top_t = (-lr.shallow_ceiling_m - preset.depth_deep) / span
		if lr.shallow_ramp_share > 0.0:
			ramp_k = steps.size() - 1
			ramp_lo = _quantile(sorted_u, 1.0 - terrace - lr.shallow_ramp_share)
	var tilt_dir: float = rng.randf_range(0.0, TAU)
	if grade > 0.0:
		tilt_dir = grade_dir
	var tilt_amount: float = rng.randf_range(lr.tilt_range.x, lr.tilt_range.y)
	var tilt_scale: float = maxf(preset.width_m, preset.length_m)

	var wvar_noise: TerrainNoise = _fbm(seed_value + 3, 700.0, 3)
	var rim_noises: Array[TerrainNoise] = []
	for k: int in range(steps.size()):
		rim_noises.append(_fbm(seed_value + 4 + k, 500.0, 3))
	var swale_noise: TerrainNoise = _fbm(seed_value + 6, 450.0, 4, 0.55)
	var rough_noise: TerrainNoise = _fbm(seed_value + 8, 220.0, 3)
	var width_div: float = sqrt(maxf(levels.size() - 2, 1))
	var h: PackedFloat32Array = PackedFloat32Array()
	h.resize(n)
	for j: int in range(nz):
		var z: float = -hl + j * preset.cell_m
		for i: int in range(nx):
			var idx: int = j * nx + i
			var x: float = -hw + i * preset.cell_m
			var ui: float = u[idx]
			var wvar: float = wvar_noise.fbm(x, z) * 0.5 + 0.5
			var width: float = 0.015 + 0.09 * pow(maxf(wvar, 0.0), 1.5) / width_div
			var t: float = levels[0]
			for k: int in range(steps.size()):
				var sk: float = steps[k] + rim_noises[k].fbm(x, z) * 0.05
				if k == ramp_k:
					# The ramp ends at the step, so the terrace's whole share reaches its level.
					t += (levels[k + 1] - levels[k]) * _smoothstep(ramp_lo, steps[k], ui + steps[k] - sk)
				else:
					t += (levels[k + 1] - levels[k]) * _smoothstep(0.0, 1.0, (ui - sk + width) / (2.0 * width))
			var swale: float = swale_noise.fbm(wxs[idx], wzs[idx])
			var rough: float = rough_noise.ridged(wxs[idx], wzs[idx]) * 0.5 + 0.5 - 0.35
			t = t + swale * (0.025 + 0.03 * t) + rough * 0.03 * t * t
			var tilt: float = (x * cos(tilt_dir) + z * sin(tilt_dir)) / tilt_scale
			t = clampf(t + tilt * tilt_amount, 0.0, top_t)
			h[idx] = preset.depth_deep + t * span
	return h


## Dirichlet(alpha, ..., alpha) draw. The shape is rounded to a whole number so each gamma is a sum of
## exponentials (the prototype uses 6).
static func _dirichlet(rng: RandomNumberGenerator, n: int, alpha: float) -> Array[float]:
	var shape: int = maxi(int(round(alpha)), 1)
	var g: Array[float] = []
	var total: float = 0.0
	for _i: int in range(n):
		var s: float = 0.0
		for _k: int in range(shape):
			s += -log(maxf(1.0 - rng.randf(), 1.0e-12))
		g.append(s)
		total += s
	for i: int in range(n):
		g[i] /= total
	return g


## Linear-interpolated quantile of an ascending array.
static func _quantile(sorted_vals: PackedFloat32Array, q: float) -> float:
	var pos: float = clampf(q, 0.0, 1.0) * (sorted_vals.size() - 1)
	var lo: int = int(floor(pos))
	var hi: int = mini(lo + 1, sorted_vals.size() - 1)
	return lerpf(sorted_vals[lo], sorted_vals[hi], pos - lo)


## Apply [code]h = smin(h, h - delta, k)[/code] over a window and, outside it (delta 0), the same formula's
## uniform -k/4, so the field stays continuous at the window's edge. [param deltas] holds delta per window cell.
static func _press_down(h: PackedFloat32Array, nx: int, nz: int, win: Rect2i, deltas: PackedFloat32Array, k: float) -> void:
	for j: int in range(nz):
		for i: int in range(nx):
			var idx: int = j * nx + i
			var a: float = h[idx]
			var delta: float = 0.0
			if i >= win.position.x and i < win.end.x and j >= win.position.y and j < win.end.y:
				delta = deltas[(j - win.position.y) * win.size.x + (i - win.position.x)]
			h[idx] = _smin(a, a - delta, k)


## The same for [code]smax(h, h + delta, k)[/code].
static func _press_up(h: PackedFloat32Array, nx: int, nz: int, win: Rect2i, deltas: PackedFloat32Array, k: float) -> void:
	for j: int in range(nz):
		for i: int in range(nx):
			var idx: int = j * nx + i
			var a: float = h[idx]
			var delta: float = 0.0
			if i >= win.position.x and i < win.end.x and j >= win.position.y and j < win.end.y:
				delta = deltas[(j - win.position.y) * win.size.x + (i - win.position.x)]
			h[idx] = _smax(a, a + delta, k)


const BLOCK: int = 4


## A trough along a spline: warped edge, swelling and pinching width, one cliff wall and one ramp (swapping
## sides along it), an undulating floor.
static func _chasm(h: PackedFloat32Array, preset: MapPreset, lr: LandformRules, pts: PackedVector2Array,
		half_width: float, depth: float, seed_value: int, head_fade: float) -> void:
	var cull: float = half_width * 1.5 + 60.0
	var b: Array[Vector2] = _bounds(pts)
	var win: Rect2i = _window(preset, b[0], b[1], cull)
	var warp: Warp = Warp.new(seed_value + 1, 260.0, 55.0)
	var swell_noise: TerrainNoise = _fbm(seed_value + 2, 1.0, 2)
	var which_noise: TerrainNoise = _fbm(seed_value + 3, 1.0, 1)
	var floor_noise: TerrainNoise = _fbm(seed_value + 4, 160.0, 3)
	var poly: Poly = Poly.new(pts)
	var deltas: PackedFloat32Array = PackedFloat32Array()
	deltas.resize(win.size.x * win.size.y)
	var hw: float = preset.width_m / 2.0
	var hl: float = preset.length_m / 2.0
	# Per block of cells, the segments that can be nearest to any cell in it (the warp moves a cell's query
	# point by at most about 1.5 x its amount); blocks with none are skipped.
	var bw: int = (win.size.x + BLOCK - 1) / BLOCK
	var bh: int = (win.size.y + BLOCK - 1) / BLOCK
	var reach: float = cull + 55.0 * 1.5 + BLOCK * preset.cell_m * 0.75
	var lists: Array[PackedInt32Array] = []
	for bj: int in range(bh):
		for bi: int in range(bw):
			lists.append(poly.near(-hw + (win.position.x + bi * BLOCK + BLOCK / 2.0) * preset.cell_m,
					-hl + (win.position.y + bj * BLOCK + BLOCK / 2.0) * preset.cell_m, reach))
	for jj: int in range(win.size.y):
		var z: float = -hl + (win.position.y + jj) * preset.cell_m
		for ii: int in range(win.size.x):
			var list: PackedInt32Array = lists[(jj / BLOCK) * bw + ii / BLOCK]
			if list.is_empty():
				continue
			var x: float = -hw + (win.position.x + ii) * preset.cell_m
			var w: Vector2 = warp.at(x, z)
			poly.query(w.x, w.y, list)
			if poly.d > cull:
				continue
			var t: float = poly.t
			var along: float = _smoothstep(0.0, head_fade, t) * (1.0 - _smoothstep(0.88, 1.0, t))
			if along <= 0.0:
				continue
			var swell: float = 1.0 + 0.45 * swell_noise.fbm(t * 9.0, 3.7)
			var wd: float = half_width * (0.5 + 0.5 * t) * swell
			var which: float = which_noise.fbm(t * 4.0, 9.1)
			var cliff_side: float = signf(which) * poly.side
			var sharp: float = 2.6 if cliff_side > 0.0 else 0.9
			var r: float = clampf(poly.d / maxf(wd, 1.0), 0.0, 1.5)
			var profile: float = pow(1.0 - _smoothstep(0.35, 1.0, r), 1.0 / sharp)
			if profile <= 0.0:
				continue
			var floor_var: float = 1.0 + 0.18 * floor_noise.fbm(x, z)
			deltas[jj * win.size.x + ii] = depth * (0.5 + 0.5 * t) * along * floor_var * profile
	_press_down(h, preset.nx(), preset.nz(), win, deltas, lr.chasm_blend_m)


## A collapse pit: two or three overlapping lobes on warped coordinates, so the rim is scalloped, with a ledge
## part way down on some.
static func _pit(h: PackedFloat32Array, preset: MapPreset, lr: LandformRules, c: Vector2, radius: float,
		depth: float, seed_value: int, ellipse: float, angle: float) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var n_lobes: int = rng.randi_range(2, 3)
	var offs: Array[Vector2] = []
	var rads: Array[float] = []
	var angs: Array[float] = []
	for k: int in range(n_lobes):
		if k == 0:
			offs.append(Vector2.ZERO)
			rads.append(radius)
			angs.append(angle + rng.randfn(0.0, 0.6))
		else:
			offs.append(Vector2(rng.randfn(0.0, 0.45 * radius), rng.randfn(0.0, 0.45 * radius)))
			rads.append(radius * rng.randf_range(0.55, 0.85))
			angs.append(angle + rng.randfn(0.0, 0.6))
	var ledge: bool = rng.randf() < 0.5
	var win: Rect2i = _window(preset, c, c, radius * 3.5)
	var warp: Warp = Warp.new(seed_value + 1, 140.0, 0.35 * radius)
	var deltas: PackedFloat32Array = PackedFloat32Array()
	deltas.resize(win.size.x * win.size.y)
	var hw: float = preset.width_m / 2.0
	var hl: float = preset.length_m / 2.0
	for jj: int in range(win.size.y):
		var z: float = -hl + (win.position.y + jj) * preset.cell_m
		for ii: int in range(win.size.x):
			var x: float = -hw + (win.position.x + ii) * preset.cell_m
			var w: Vector2 = warp.at(x, z)
			var r: float = INF
			for k: int in range(n_lobes):
				var dx: float = w.x - (c.x + offs[k].x)
				var dz: float = w.y - (c.y + offs[k].y)
				var ex: float = dx * cos(angs[k]) + dz * sin(angs[k])
				var ez: float = -dx * sin(angs[k]) + dz * cos(angs[k])
				r = minf(r, sqrt((ex / rads[k]) * (ex / rads[k]) + (ez / (rads[k] * ellipse)) * (ez / (rads[k] * ellipse))))
			var profile: float = 1.0 - _smoothstep(0.62, 1.0, r)
			if ledge:
				profile = maxf(profile * 0.35, 1.0 - _smoothstep(0.35, 0.75, r))
			deltas[jj * win.size.x + ii] = depth * profile
	_press_down(h, preset.nx(), preset.nz(), win, deltas, lr.pit_blend_m)


## A mountain: an elongated cone on warped coordinates, ridged flanks with spurs and a flat or cratered top.
static func _seamount(h: PackedFloat32Array, preset: MapPreset, lr: LandformRules, c: Vector2, radius: float,
		height: float, seed_value: int) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var a: float = rng.randf_range(0.0, PI)
	var stretch: float = rng.randf_range(1.0, 1.8)
	var top: float = rng.randf_range(0.72, 0.9)
	var crater: bool = rng.randf() < lr.seamount_crater_chance
	var win: Rect2i = _window(preset, c, c, radius * stretch * 1.4 + 0.25 * radius)
	var warp: Warp = Warp.new(seed_value + 1, 300.0, 0.25 * radius)
	var ridge_noise: TerrainNoise = _fbm(seed_value + 5, 150.0, 4)
	var deltas: PackedFloat32Array = PackedFloat32Array()
	deltas.resize(win.size.x * win.size.y)
	var hw: float = preset.width_m / 2.0
	var hl: float = preset.length_m / 2.0
	for jj: int in range(win.size.y):
		var z: float = -hl + (win.position.y + jj) * preset.cell_m
		for ii: int in range(win.size.x):
			var x: float = -hw + (win.position.x + ii) * preset.cell_m
			var w: Vector2 = warp.at(x, z)
			var dx: float = w.x - c.x
			var dz: float = w.y - c.y
			var ex: float = dx * cos(a) + dz * sin(a)
			var ez: float = -dx * sin(a) + dz * cos(a)
			var r: float = sqrt((ex / (radius * stretch)) * (ex / (radius * stretch)) + (ez / radius) * (ez / radius))
			var cone: float = pow(clampf(1.0 - r, 0.0, 1.0), 1.2)
			if cone <= 0.0:
				continue
			var ridge: float = ridge_noise.ridged(w.x, w.y) * 0.5 + 0.5
			var shape: float = cone * (0.65 + 0.6 * ridge * (0.4 + 0.6 * cone))
			shape = minf(shape, top + (shape - top) * 0.15)
			if crater:
				shape -= 0.12 * (1.0 - _smoothstep(0.0, 0.18, r))
			deltas[jj * win.size.x + ii] = height * shape
	_press_up(h, preset.nx(), preset.nz(), win, deltas, 10.0)


## A flat-topped bank: an elongated plateau on warped, noisy edges, a steep flank and a soft knee into the
## slope. The top sits [param top_y] (negative, metres) and is pressed up from the existing terrain; cells it
## raises are marked in [param mask] so the shallow clamp leaves them alone.
static func _bank(h: PackedFloat32Array, mask: PackedByteArray, preset: MapPreset, lr: LandformRules, c: Vector2,
		radius: float, top_y: float, seed_value: int) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var a: float = rng.randf_range(0.0, PI)
	var stretch: float = rng.randf_range(1.0, 1.5)
	var win: Rect2i = _window(preset, c, c, radius * stretch * 1.5)
	var warp: Warp = Warp.new(seed_value + 1, 400.0, 0.2 * radius)
	var edge_noise: TerrainNoise = _fbm(seed_value + 5, 180.0, 3)
	var nx: int = preset.nx()
	var deltas: PackedFloat32Array = PackedFloat32Array()
	deltas.resize(win.size.x * win.size.y)
	var hw: float = preset.width_m / 2.0
	var hl: float = preset.length_m / 2.0
	var w: float = lr.bank_edge_frac
	for jj: int in range(win.size.y):
		var z: float = -hl + (win.position.y + jj) * preset.cell_m
		for ii: int in range(win.size.x):
			var x: float = -hw + (win.position.x + ii) * preset.cell_m
			var q: Vector2 = warp.at(x, z)
			var dx: float = q.x - c.x
			var dz: float = q.y - c.y
			var ex: float = dx * cos(a) + dz * sin(a)
			var ez: float = -dx * sin(a) + dz * cos(a)
			var r: float = sqrt((ex / (radius * stretch)) * (ex / (radius * stretch)) + (ez / radius) * (ez / radius))
			r += edge_noise.fbm(q.x, q.y) * lr.bank_edge_noise
			if r >= 1.0:
				continue
			# 1 on the plateau, falling through the flank; the knee rounds the foot of the flank.
			var s: float = clampf((r - (1.0 - w)) / w, 0.0, 1.0)
			var steep: float = 1.0 - s
			var soft: float = 1.0 - _smoothstep(0.0, 1.0, s)
			var profile: float = lerpf(steep, soft, lr.bank_knee * s)
			var idx: int = (win.position.y + jj) * nx + win.position.x + ii
			var d: float = maxf(top_y + lr.bank_blend_m / 4.0 - h[idx], 0.0) * profile
			if d > 0.0:
				deltas[jj * win.size.x + ii] = d
				mask[idx] = 1
	# Press up as _press_up does, but without its uniform k/4 lift: untouched ground must stay as it was.
	for jj: int in range(win.size.y):
		for ii: int in range(win.size.x):
			var d: float = deltas[jj * win.size.x + ii]
			if d > 0.0:
				var idx: int = (win.position.y + jj) * nx + win.position.x + ii
				h[idx] = _smax(h[idx], h[idx] + d, lr.bank_blend_m) - lr.bank_blend_m / 4.0
