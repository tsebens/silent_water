class_name TerrainDetailTile
extends RefCounted
## Stage 8, the detail pass for one tile: 64 x 64 cells of 2 m (128 m) with a 4-cell margin, from the generator's
## 10 m output. A port of tools/terrain_sketch/terrain_sketch/detail.py shaped for tiles.
##
## Every value is a function of world position, the macro grids, the rules and the sub-seed, so a tile does not
## depend on which tiles were built before it and neighbours agree on their shared edge:
## - Materials come from the macro grids (rock, scree, soft flats), bilinear to the 2 m cell.
## - Noise is sampled at world coordinates. Slump is three 8-neighbour passes, so a 4-cell margin settles it.
## - A station pad's level is the median of the unslumped ground inside its footprint, sampled on its own, so
##   every tile that touches the pad levels it to the same height. A loose site (a generated compound) gets no such
##   pad: its small pads are [TerrainStamp]s made from its station program after siting, applied last.
##
## Static and thread-safe: the [class Context] is read-only after [method prepare], and each tile makes its own noise.

## Channels per macro cell in [member Context.mat].
const _CH: int = 6
const _ROCK: int = 0
const _SCREE: int = 1
const _FLAT_SED: int = 2
const _CLIFF: int = 3
const _SED: int = 4
const _SLOPE: int = 5


## Macro-derived material fields, built once per map and shared by every tile.
class Context:
	extends RefCounted
	var height: TerrainGrid = null
	var nx: int = 0
	var nz: int = 0
	var cell_m: float = 10.0
	## Interleaved rock, scree, soft flat, cliff, sediment thickness and slope (deg) per macro cell.
	var mat: PackedFloat32Array = PackedFloat32Array()
	var placements: Array[TerrainPlacement.Placed] = []
	var stations: Dictionary = {}
	var prepare_ms: int = 0
	## The biome's layer multipliers; null is neutral.
	var bias: TerrainLayerWeights.Bias = null
	## [constant BiomeGround.CH] floats per macro cell: the biomes' blended layer bias, tint and ripple (#2333). Empty
	## when the output has no biome map: the ground is then neutral.
	var ground: PackedFloat32Array = PackedFloat32Array()
	## The seabed cut back to the rock formations (M36.3), applied to every sample at the detail spacing.
	var cut: RockCut.Field = null
	## Late pads ([TerrainStamp]), applied in order after the station pads.
	var stamps: Array[TerrainStamp] = []


## What one pad did in one tile.
class PadReport:
	extends RefCounted
	var id: StringName = &""
	## World y the pad is cut to. The same in every tile that touches it.
	var level: float = 0.0
	## Height range of the natural ground in the footprint (m).
	var relief_m: float = 0.0
	var max_relief_m: float = 0.0
	## True when the natural relief is over the station's limit. The pad is still levelled; the caller decides.
	var exceeds_relief: bool = false
	## Volumes (m3) removed and added inside this tile; shared edges count half in each tile.
	var cut_m3: float = 0.0
	var fill_m3: float = 0.0
	var max_cut_m: float = 0.0
	var max_fill_m: float = 0.0


class Tile:
	extends RefCounted
	var tx: int = 0
	var tz: int = 0
	## World (x, z) of vertex (0, 0).
	var origin: Vector2 = Vector2.ZERO
	var cell_m: float = 2.0
	## Vertices per side (tile_cells + 1); row-major, index = j * n + i, i along x.
	var n: int = 0
	var height: PackedFloat32Array = PackedFloat32Array()
	## 0..1 rock weight (sediment is the rest) and sediment thickness (m).
	var rock: PackedFloat32Array = PackedFloat32Array()
	var sediment: PackedFloat32Array = PackedFloat32Array()
	## Layer weights (mud, sand, gravel, rock, cliff rock; see [TerrainLayerWeights]), 5 per vertex, summing to 1.
	var layers: PackedFloat32Array = PackedFloat32Array()
	## The biomes' look per vertex ([constant BiomeGround.LOOK] floats: tint red, green, blue, ripple strength); empty
	## when the map has no biomes.
	var ground: PackedFloat32Array = PackedFloat32Array()
	## Boulders as world (x, z, y), and their sizes (m).
	var boulders: PackedVector3Array = PackedVector3Array()
	var boulder_sizes: PackedFloat32Array = PackedFloat32Array()
	var pads: Array[PadReport] = []
	var elapsed_us: int = 0

	func get_height(i: int, j: int) -> float:
		return height[j * n + i]

	func pad(id: StringName) -> PadReport:
		for p: PadReport in pads:
			if p.id == id:
				return p
		return null


## Tiles along x and z for [param preset]. The last row and column may overhang the map; they clamp to its edge.
static func tile_counts(preset: MapPreset) -> Vector2i:
	return Vector2i(ceili(float(preset.detail_nx() - 1) / preset.tile_cells),
			ceili(float(preset.detail_nz() - 1) / preset.tile_cells))


## World (x, z) of a tile's vertex (0, 0).
static func tile_origin(preset: MapPreset, tx: int, tz: int) -> Vector2:
	var span: float = preset.tile_cells * preset.detail_cell_m
	return Vector2(-preset.width_m / 2.0 + tx * span, -preset.length_m / 2.0 + tz * span)


## The macro fields every tile reads. Build once, hand to every [method build].
## [param tints] maps biome id to its ground tint colour, resolved from the palette by scene code (#2333).
## [param stamps] are the late pads of the generated stations, from their station programs (M32.4).
static func prepare(out: TerrainOutput, stations: StationList, preset: MapPreset, rules: TerrainRules,
		bias: TerrainLayerWeights.Bias = null, tints: Dictionary = {}, stamps: Array[TerrainStamp] = []) -> Context:
	var t0: int = Time.get_ticks_msec()
	var d: DetailRules = rules.detail
	var c: Context = Context.new()
	var hg: TerrainGrid = out.height
	c.height = hg
	c.bias = bias
	c.nx = hg.nx
	c.nz = hg.nz
	c.cell_m = hg.cell_m
	var cnt: int = c.nx * c.nz
	var rock: PackedFloat32Array = PackedFloat32Array()
	rock.resize(cnt)
	var slope: PackedFloat32Array = PackedFloat32Array()
	slope.resize(cnt)
	var hd: PackedFloat32Array = hg.data
	for j: int in range(c.nz):
		var jm: int = maxi(j - 1, 0)
		var jp: int = mini(j + 1, c.nz - 1)
		for i: int in range(c.nx):
			var im: int = maxi(i - 1, 0)
			var ip: int = mini(i + 1, c.nx - 1)
			var gx: float = (hd[j * c.nx + ip] - hd[j * c.nx + im]) / ((ip - im) * c.cell_m)
			var gz: float = (hd[jp * c.nx + i] - hd[jm * c.nx + i]) / ((jp - jm) * c.cell_m)
			var s: float = rad_to_deg(atan(sqrt(gx * gx + gz * gz)))
			var k: int = j * c.nx + i
			var sed: float = 0.0
			if out.sediment != null:
				sed = maxf(out.sediment.data[k], 0.0)
			slope[k] = s
			rock[k] = smoothstep(d.rock_slope_lo_deg, d.rock_slope_hi_deg, s) * (1.0 - smoothstep(1.0, 4.0, sed))
	# Within about 40 m of firm rock: a separable maximum of the rock mask.
	var r: int = maxi(int(ceil(40.0 / c.cell_m)), 1)
	var row_max: PackedFloat32Array = PackedFloat32Array()
	row_max.resize(cnt)
	for j: int in range(c.nz):
		for i: int in range(c.nx):
			var m: float = 0.0
			for q: int in range(maxi(i - r, 0), mini(i + r, c.nx - 1) + 1):
				if rock[j * c.nx + q] > 0.5:
					m = 1.0
					break
			row_max[j * c.nx + i] = m
	c.mat.resize(cnt * _CH)
	for j: int in range(c.nz):
		for i: int in range(c.nx):
			var m: float = 0.0
			for q: int in range(maxi(j - r, 0), mini(j + r, c.nz - 1) + 1):
				if row_max[q * c.nx + i] > 0.0:
					m = 1.0
					break
			var k: int = j * c.nx + i
			var s: float = slope[k]
			var rk: float = rock[k]
			var b: int = k * _CH
			c.mat[b + _ROCK] = rk
			c.mat[b + _SCREE] = m * (1.0 - rk) * smoothstep(8.0, 18.0, s) * (1.0 - smoothstep(30.0, 40.0, s))
			c.mat[b + _FLAT_SED] = (1.0 - rk) * (1.0 - smoothstep(4.0, 9.0, s))
			c.mat[b + _CLIFF] = rk * smoothstep(28.0, 45.0, s)
			c.mat[b + _SED] = out.sediment.data[k] if out.sediment != null else 0.0
			c.mat[b + _SLOPE] = s
	var bm: BiomeMap.Result = out.biome_map
	if bm != null and bm.nx == c.nx and bm.nz == c.nz and not bm.ids.is_empty():
		c.ground = BiomeGround.blend(bm, BiomeGround.defs(), tints)
	for s: StationEntry in stations.stations:
		c.stations[s.id] = s
	# In station-list order, so overlapping pads are applied in the same order everywhere.
	for s: StationEntry in stations.stations:
		if out.placements.has(s.id) and s.levels_footprint:
			c.placements.append(out.placements[s.id])
	# A power plant stands on a levelled pad like a station's (#2363), after the stations', in junction order.
	if out.network != null:
		for j: NetworkJunction in out.network.junctions:
			if j.size == NetworkJunction.Size.PLANT:
				c.placements.append(plant_pad(j))
	c.cut = RockCut.Field.make(out.formations)
	c.stamps = stamps.duplicate()
	c.prepare_ms = Time.get_ticks_msec() - t0
	return c


## The pad of power plant [param j]: a placement of [constant NetworkJunction.PLANT_FOOTPRINT_M] at its position.
static func plant_pad(j: NetworkJunction) -> TerrainPlacement.Placed:
	var p: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
	p.id = StringName("plant_%d" % j.id)
	p.x = j.position.x
	p.y = j.position.y
	p.z = j.position.z
	p.footprint_m = NetworkJunction.PLANT_FOOTPRINT_M
	return p


## Builds tile (tx, tz). [param context] comes from [method prepare]; pass null to build it for this one call.
static func build(out: TerrainOutput, stations: StationList, preset: MapPreset, rules: TerrainRules,
		tx: int, tz: int, seed_value: int, context: Context = null) -> Tile:
	var t0: int = Time.get_ticks_usec()
	var c: Context = context if context != null else prepare(out, stations, preset, rules)
	var d: DetailRules = rules.detail
	var cell: float = preset.detail_cell_m
	var n: int = preset.tile_cells + 1
	var margin: int = preset.tile_margin_cells
	var w: int = n + 2 * margin
	var tile: Tile = Tile.new()
	tile.tx = tx
	tile.tz = tz
	tile.cell_m = cell
	tile.n = n
	tile.origin = tile_origin(preset, tx, tz)
	var noises: Array[FastNoiseLite] = _noises(seed_value, d)

	var win_x: float = tile.origin.x - margin * cell
	var win_z: float = tile.origin.y - margin * cell
	var win: Field = _ground(c, d, noises, seed_value, win_x, win_z, cell, w, w)

	_slump(win.height, w, cell, d)
	_cut_back(c, win.height, win_x, win_z, cell, w)

	# The tile is the window without its margin.
	tile.height.resize(n * n)
	tile.rock.resize(n * n)
	tile.sediment.resize(n * n)
	tile.layers.resize(n * n * TerrainLayerWeights.COUNT)
	var has_ground: bool = win.ground.size() == w * w * BiomeGround.LOOK
	if has_ground:
		tile.ground.resize(n * n * BiomeGround.LOOK)
	for j: int in range(n):
		for i: int in range(n):
			var kw: int = (j + margin) * w + i + margin
			var k: int = j * n + i
			tile.height[k] = win.height[kw]
			tile.rock[k] = win.rock[kw]
			tile.sediment[k] = win.sediment[kw]
			for q: int in range(TerrainLayerWeights.COUNT):
				tile.layers[k * TerrainLayerWeights.COUNT + q] = win.layers[kw * TerrainLayerWeights.COUNT + q]
			if has_ground:
				for q: int in range(BiomeGround.LOOK):
					tile.ground[k * BiomeGround.LOOK + q] = win.ground[kw * BiomeGround.LOOK + q]

	var tile_span: float = preset.tile_cells * cell
	var touching: Array[PadReport] = []
	var pad_centres: Array[Vector3] = []
	for p: TerrainPlacement.Placed in c.placements:
		var r: float = p.footprint_m
		var reach: float = r * d.pad_falloff
		if p.x + reach < tile.origin.x or p.x - reach > tile.origin.x + tile_span \
				or p.z + reach < tile.origin.y or p.z - reach > tile.origin.y + tile_span:
			continue
		var rep: PadReport = _level_pad(c, d, noises, seed_value, p, cell, tile)
		touching.append(rep)
		pad_centres.append(Vector3(p.x, p.z, r))
	tile.pads = touching
	var stamped: Array[TerrainStamp] = _stamp(c, tile)

	_scatter_boulders(d, tile, win, margin, w, seed_value, preset, pad_centres, stamped)
	tile.elapsed_us = Time.get_ticks_usec() - t0
	return tile


## The seabed cut back to the rock formations (M36.3), sample by sample: after the slump, so the cut's steps stand and
## the result at a point does not depend on its neighbours (tiles agree on their shared edges). The macro grid was cut
## already; this is the same cut at the detail spacing.
static func _cut_back(c: Context, h: PackedFloat32Array, x0: float, z0: float, cell: float, w: int) -> void:
	if c.cut == null or c.cut.is_empty():
		return
	var only: PackedInt32Array = c.cut.touching(Rect2(x0, z0, (w - 1) * cell, (w - 1) * cell))
	if only.is_empty():
		return
	for j: int in w:
		for i: int in w:
			var k: int = j * w + i
			h[k] = c.cut.height_at(x0 + i * cell, z0 + j * cell, h[k], only)


## The unslumped ground over a rectangle of samples.
class Field:
	extends RefCounted
	var height: PackedFloat32Array = PackedFloat32Array()
	var rock: PackedFloat32Array = PackedFloat32Array()
	var sediment: PackedFloat32Array = PackedFloat32Array()
	var scree: PackedFloat32Array = PackedFloat32Array()
	## 5 layer weights per sample.
	var layers: PackedFloat32Array = PackedFloat32Array()
	## [constant BiomeGround.LOOK] floats per sample; empty without biomes.
	var ground: PackedFloat32Array = PackedFloat32Array()
	## Macro slope (deg), bilinear.
	var slope: PackedFloat32Array = PackedFloat32Array()


## Seven noise layers and the strata offset; see [method _ground] for what each does.
const _N_RUG: int = 0
const _N_CRAG: int = 1
const _N_BLOCK: int = 2
const _N_STRATA_OFF: int = 3
const _N_THICK: int = 4
const _N_PHASE: int = 5
const _N_LUMP: int = 6
const _N_STRATA_SHIFT: int = 7


static func _noises(seed_value: int, d: DetailRules) -> Array[FastNoiseLite]:
	# [wavelength, fractal, octaves, gain, warp, seed offset]
	var spec: Array = [
		[70.0, FastNoiseLite.FRACTAL_FBM, 5, 0.6, true, 904],
		[d.crag_wavelength, FastNoiseLite.FRACTAL_RIDGED, 4, 0.5, true, 902],
		[18.0, FastNoiseLite.FRACTAL_RIDGED, 2, 0.5, false, 908],
		[60.0, FastNoiseLite.FRACTAL_FBM, 2, 0.5, false, 903],
		[400.0, FastNoiseLite.FRACTAL_FBM, 2, 0.5, false, 909],
		[90.0, FastNoiseLite.FRACTAL_FBM, 3, 0.5, false, 907],
		[9.0, FastNoiseLite.FRACTAL_FBM, 2, 0.5, false, 905],
		[150.0, FastNoiseLite.FRACTAL_FBM, 3, 0.5, false, 910],
	]
	var out: Array[FastNoiseLite] = []
	for sp: Array in spec:
		var f: FastNoiseLite = FastNoiseLite.new()
		f.seed = seed_value + int(sp[5])
		f.noise_type = FastNoiseLite.TYPE_PERLIN
		f.frequency = 1.0 / float(sp[0])
		f.fractal_type = sp[1]
		f.fractal_octaves = sp[2]
		f.fractal_gain = sp[3]
		if sp[4]:
			f.domain_warp_enabled = true
			f.domain_warp_amplitude = 18.0
			f.domain_warp_frequency = 1.0 / 120.0
		out.append(f)
	return out


## Ground height (before slump and pads) at an nx x nz rectangle of samples [param step] apart from (ox, oz).
## Upsamples the macro heights (Catmull-Rom), adds crags, strata, rugosity, scree and sand waves by material.
static func _ground(c: Context, d: DetailRules, noises: Array[FastNoiseLite], seed_value: int,
		ox: float, oz: float, step: float, nx: int, nz: int) -> Field:
	var f: Field = Field.new()
	var cnt: int = nx * nz
	f.height.resize(cnt)
	f.rock.resize(cnt)
	f.sediment.resize(cnt)
	f.scree.resize(cnt)
	f.slope.resize(cnt)
	f.layers.resize(cnt * TerrainLayerWeights.COUNT)
	var gr: PackedFloat32Array = c.ground
	var has_ground: bool = gr.size() == c.nx * c.nz * BiomeGround.CH
	var gv: PackedFloat32Array = PackedFloat32Array()
	if has_ground:
		f.ground.resize(cnt * BiomeGround.LOOK)
		gv.resize(BiomeGround.CH)
	var hd: PackedFloat32Array = c.height.data
	var mat: PackedFloat32Array = c.mat
	var mnx: int = c.nx
	var mnz: int = c.nz
	var mc: float = c.cell_m
	var half_w: float = c.height.width_m() / 2.0
	var half_l: float = c.height.length_m() / 2.0
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value + 906
	var ang: float = rng.randf_range(0.0, PI)
	var ca: float = cos(ang)
	var sa: float = sin(ang)
	var n_rug: FastNoiseLite = noises[_N_RUG]
	var n_crag: FastNoiseLite = noises[_N_CRAG]
	var n_block: FastNoiseLite = noises[_N_BLOCK]
	var n_off: FastNoiseLite = noises[_N_STRATA_OFF]
	var n_thick: FastNoiseLite = noises[_N_THICK]
	var n_phase: FastNoiseLite = noises[_N_PHASE]
	var n_lump: FastNoiseLite = noises[_N_LUMP]
	var n_shift: FastNoiseLite = noises[_N_STRATA_SHIFT]
	var wxs: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var wzs: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var cols: PackedInt32Array = PackedInt32Array([0, 0, 0, 0])
	for j: int in range(nz):
		var z: float = oz + j * step
		var fz: float = clampf((z + half_l) / mc, 0.0, mnz - 1.0)
		var j0: int = clampi(int(floor(fz)), 0, mnz - 2)
		var tz: float = fz - j0
		_cubic(tz, wzs)
		for i: int in range(nx):
			var x: float = ox + i * step
			var fx: float = clampf((x + half_w) / mc, 0.0, mnx - 1.0)
			var i0: int = clampi(int(floor(fx)), 0, mnx - 2)
			var tx: float = fx - i0
			_cubic(tx, wxs)
			for a: int in range(4):
				cols[a] = clampi(i0 - 1 + a, 0, mnx - 1)
			var h: float = 0.0
			for b: int in range(4):
				var row: int = clampi(j0 - 1 + b, 0, mnz - 1) * mnx
				h += (hd[row + cols[0]] * wxs[0] + hd[row + cols[1]] * wxs[1]
						+ hd[row + cols[2]] * wxs[2] + hd[row + cols[3]] * wxs[3]) * wzs[b]
			# Materials, bilinear.
			var b00: int = (j0 * mnx + i0) * _CH
			var b10: int = b00 + _CH
			var b01: int = b00 + mnx * _CH
			var b11: int = b01 + _CH
			var w00: float = (1.0 - tx) * (1.0 - tz)
			var w10: float = tx * (1.0 - tz)
			var w01: float = (1.0 - tx) * tz
			var w11: float = tx * tz
			var rock: float = mat[b00 + _ROCK] * w00 + mat[b10 + _ROCK] * w10 + mat[b01 + _ROCK] * w01 + mat[b11 + _ROCK] * w11
			var scree: float = mat[b00 + _SCREE] * w00 + mat[b10 + _SCREE] * w10 + mat[b01 + _SCREE] * w01 + mat[b11 + _SCREE] * w11
			var flat_sed: float = mat[b00 + _FLAT_SED] * w00 + mat[b10 + _FLAT_SED] * w10 + mat[b01 + _FLAT_SED] * w01 + mat[b11 + _FLAT_SED] * w11
			var cliff: float = mat[b00 + _CLIFF] * w00 + mat[b10 + _CLIFF] * w10 + mat[b01 + _CLIFF] * w01 + mat[b11 + _CLIFF] * w11
			f.slope[j * nx + i] = mat[b00 + _SLOPE] * w00 + mat[b10 + _SLOPE] * w10 + mat[b01 + _SLOPE] * w01 + mat[b11 + _SLOPE] * w11
			var sed: float = maxf(mat[b00 + _SED] * w00 + mat[b10 + _SED] * w10 + mat[b01 + _SED] * w01 + mat[b11 + _SED] * w11, 0.0)

			if rock > 0.002:
				# Crags, then strata ledges on cliffs, then a blocky texture; all on rock only.
				h += ((n_crag.get_noise_2d(x, z) + 1.0) * 0.5 - 0.35) * d.crag_amp * rock
				if cliff > 0.002:
					var thick: float = d.strata_height * (1.0 + 0.45 * n_thick.get_noise_2d(x, z))
					var shift: float = n_shift.get_noise_2d(x, z) * d.strata_height * 0.8
					var q: float = (h + shift) / thick
					var band: float = floorf(q)
					var strata: float = (band + smoothstep(0.25, 0.75, q - band)) * thick - shift \
							+ n_off.get_noise_2d(x, band * 37.0) * 1.5
					h += (strata - h) * d.strata_strength * cliff
				h += ((n_block.get_noise_2d(x, z) + 1.0) * 0.5 - 0.4) * 1.8 * rock
			h += n_rug.get_noise_2d(x, z) * d.rugosity_amp * (0.45 + 0.55 * rock)
			if scree > 0.002:
				h += n_lump.get_noise_2d(x, z) * d.scree_amp * scree
			if flat_sed > 0.002:
				var phase: float = (x * ca + z * sa) / d.ripple_wavelength * TAU + n_phase.get_noise_2d(x, z) * 4.0
				var ripple: float = (absf(sin(phase * 0.5)) - 0.6) * 2.0 * d.ripple_amp
				h += ripple * flat_sed * (0.55 + 0.45 * smoothstep(0.3, 2.0, sed))
			var k: int = j * nx + i
			f.height[k] = h
			if has_ground:
				var g00: int = (j0 * mnx + i0) * BiomeGround.CH
				var g10: int = g00 + BiomeGround.CH
				var g01: int = g00 + mnx * BiomeGround.CH
				var g11: int = g01 + BiomeGround.CH
				for q: int in range(BiomeGround.CH):
					gv[q] = gr[g00 + q] * w00 + gr[g10 + q] * w10 + gr[g01 + q] * w01 + gr[g11 + q] * w11
				var gb: int = (j * nx + i) * BiomeGround.LOOK
				f.ground[gb] = gv[BiomeGround.TINT]
				f.ground[gb + 1] = gv[BiomeGround.TINT + 1]
				f.ground[gb + 2] = gv[BiomeGround.TINT + 2]
				f.ground[gb + 3] = gv[BiomeGround.RIPPLE]
			var lw: PackedFloat32Array = TerrainLayerWeights.from_fields(rock, scree, flat_sed, cliff, sed, c.bias, gv)
			for q: int in range(TerrainLayerWeights.COUNT):
				f.layers[k * TerrainLayerWeights.COUNT + q] = lw[q]
			f.rock[k] = rock
			f.sediment[k] = sed
			f.scree[k] = scree
	return f


## Catmull-Rom weights for the four samples around a cell, at fraction t.
static func _cubic(t: float, out: PackedFloat32Array) -> void:
	var t2: float = t * t
	var t3: float = t2 * t
	out[0] = -0.5 * t3 + t2 - 0.5 * t
	out[1] = 1.5 * t3 - 2.5 * t2 + 1.0
	out[2] = -1.5 * t3 + 2.0 * t2 + 0.5 * t
	out[3] = 0.5 * t3 - 0.5 * t2


## Thermal slump, in place: where a pair of neighbours is steeper than the talus angle, move height downhill.
## Cells within [member iterations] of the array edge are incomplete; the tile's margin covers that.
static func _slump(h: PackedFloat32Array, w: int, cell: float, d: DetailRules) -> void:
	var tan_t: float = tan(deg_to_rad(d.talus_deg))
	var delta: PackedFloat32Array = PackedFloat32Array()
	delta.resize(w * w)
	var rate: float = d.slump_rate
	var lim1: float = tan_t * cell
	var lim2: float = lim1 * 1.4142136
	for _it: int in range(d.slump_iterations):
		delta.fill(0.0)
		for j: int in range(w - 1):
			for i: int in range(1, w - 1):
				var k: int = j * w + i
				var hk: float = h[k]
				var e: float = hk - h[k + 1]
				var ex: float = absf(e) - lim1
				if ex > 0.0:
					var m: float = ex * rate * signf(e)
					delta[k] -= m
					delta[k + 1] += m
				e = hk - h[k + w]
				ex = absf(e) - lim1
				if ex > 0.0:
					var m: float = ex * rate * signf(e)
					delta[k] -= m
					delta[k + w] += m
				e = hk - h[k + w + 1]
				ex = absf(e) - lim2
				if ex > 0.0:
					var m: float = ex * rate * signf(e)
					delta[k] -= m
					delta[k + w + 1] += m
				e = hk - h[k + w - 1]
				ex = absf(e) - lim2
				if ex > 0.0:
					var m: float = ex * rate * signf(e)
					delta[k] -= m
					delta[k + w - 1] += m
		for k: int in range(w * w):
			h[k] += delta[k]


## Levels one pad into the tile. Its level and relief come from the natural ground in the footprint, sampled
## independently of the tile, so every tile touching the pad agrees.
static func _level_pad(c: Context, d: DetailRules, noises: Array[FastNoiseLite], seed_value: int,
		p: TerrainPlacement.Placed, cell: float, tile: Tile) -> PadReport:
	var r: float = p.footprint_m
	var rep: PadReport = PadReport.new()
	rep.id = p.id
	var entry: StationEntry = c.stations.get(p.id)
	rep.max_relief_m = entry.max_relief_m if entry != null else INF

	# Sample the footprint on a grid centred on the pad, about 17 samples across.
	var step: float = maxf(cell, r / 8.0)
	var k: int = int(ceil(r / step))
	var side: int = 2 * k + 1
	var f: Field = _ground(c, d, noises, seed_value, p.x - k * step, p.z - k * step, step, side, side)
	var inside: PackedFloat32Array = PackedFloat32Array()
	for j: int in range(side):
		for i: int in range(side):
			if Vector2((i - k) * step, (j - k) * step).length() <= r:
				inside.append(f.height[j * side + i])
	inside.sort()
	rep.level = inside[inside.size() / 2] if inside.size() % 2 == 1 \
			else 0.5 * (inside[inside.size() / 2 - 1] + inside[inside.size() / 2])
	rep.relief_m = inside[inside.size() - 1] - inside[0]
	rep.exceeds_relief = rep.relief_m > rep.max_relief_m

	var n: int = tile.n
	var area: float = cell * cell
	var reach: float = r * d.pad_falloff
	for j: int in range(n):
		var z: float = tile.origin.y + j * cell
		if absf(z - p.z) > reach:
			continue
		var wj: float = 0.5 if j == 0 or j == n - 1 else 1.0
		for i: int in range(n):
			var x: float = tile.origin.x + i * cell
			var dist: float = Vector2(x - p.x, z - p.z).length()
			if dist >= reach:
				continue
			var wt: float = 1.0 - smoothstep(r, reach, dist)
			var idx: int = j * n + i
			var h: float = tile.height[idx]
			var delta: float = (rep.level - h) * wt
			tile.height[idx] = h + delta
			tile.rock[idx] *= 1.0 - wt
			# A pad is firm sand: the other layers fade out and sand takes their place.
			var lb: int = idx * TerrainLayerWeights.COUNT
			for q: int in range(TerrainLayerWeights.COUNT):
				tile.layers[lb + q] *= 1.0 - wt
			tile.layers[lb + TerrainLayerWeights.SAND] += wt
			var share: float = wj * (0.5 if i == 0 or i == n - 1 else 1.0) * area
			if delta < 0.0:
				rep.cut_m3 -= delta * share
				rep.max_cut_m = maxf(rep.max_cut_m, -delta)
			else:
				rep.fill_m3 += delta * share
				rep.max_fill_m = maxf(rep.max_fill_m, delta)
	return rep


## Applies the late pads that reach this tile, in order, and returns them. Each vertex depends only on its own
## height and position, so tiles agree on their shared edges. A filled pad is firm sand, like a station pad.
static func _stamp(c: Context, tile: Tile) -> Array[TerrainStamp]:
	var out: Array[TerrainStamp] = []
	var span: float = (tile.n - 1) * tile.cell_m
	var bounds: Rect2 = Rect2(tile.origin, Vector2(span, span))
	for st: TerrainStamp in c.stamps:
		if not st.reach().intersects(bounds, true):
			continue
		out.append(st)
		for j: int in range(tile.n):
			var z: float = tile.origin.y + j * tile.cell_m
			for i: int in range(tile.n):
				var x: float = tile.origin.x + i * tile.cell_m
				var wt: float = st.weight(x, z)
				if wt <= 0.0:
					continue
				var idx: int = j * tile.n + i
				var h: float = tile.height[idx]
				var nh: float = st.apply(x, z, h)
				tile.height[idx] = nh
				if not st.fill:
					continue
				tile.rock[idx] *= 1.0 - wt
				var lb: int = idx * TerrainLayerWeights.COUNT
				for q: int in range(TerrainLayerWeights.COUNT):
					tile.layers[lb + q] *= 1.0 - wt
				tile.layers[lb + TerrainLayerWeights.SAND] += wt
	return out


## Boulders on and below rock, inside this tile only (half-open, so none is counted by two tiles). None on a pad, nor
## inside a late pad's rectangle.
static func _scatter_boulders(d: DetailRules, tile: Tile, win: Field, margin: int, w: int,
		seed_value: int, preset: MapPreset, pads: Array[Vector3], stamps: Array[TerrainStamp] = []) -> void:
	var span: float = preset.tile_cells * tile.cell_m
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([seed_value, tile.tx, tile.tz, 911])
	var expect: float = d.boulders_per_km2 * span * span / 1.0e6
	var cap: int = int(expect + rng.randf())
	var tries: int = int(ceil(expect * 4.0)) + 4
	for _t: int in range(tries):
		if tile.boulders.size() >= cap:
			break
		var lx: float = rng.randf() * span
		var lz: float = rng.randf() * span
		var size: float = exp(rng.randfn(log(d.boulder_size_m), 0.45))
		var keep: float = rng.randf()
		var i: int = mini(int(lx / tile.cell_m + 0.5), tile.n - 1)
		var j: int = mini(int(lz / tile.cell_m + 0.5), tile.n - 1)
		var kw: int = (j + margin) * w + i + margin
		var weight: float = clampf(win.scree[kw] + win.rock[kw] * 0.25, 0.0, 1.0)
		if keep >= weight:
			continue
		var x: float = tile.origin.x + lx
		var z: float = tile.origin.y + lz
		var on_pad: bool = false
		for pd: Vector3 in pads:
			if Vector2(x - pd.x, z - pd.y).length() <= pd.z:
				on_pad = true
				break
		for st: TerrainStamp in stamps:
			if st.rect.has_point(Vector2(x, z)):
				on_pad = true
				break
		if on_pad:
			continue
		tile.boulders.append(Vector3(x, z, tile.height[j * tile.n + i]))
		tile.boulder_sizes.append(size)
