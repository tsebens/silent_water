@tool
class_name TerrainLabLayerModel
extends RefCounted
## View model for the Terrain Lab's overlay layers: which layers are on (remembered per machine) and, for a
## finished [TerrainOutput], the per-cell colours of each texture layer plus the marker, footprint and contour
## data the map view drapes on the terrain. Pure data in and out; nothing here needs a scene.

## Layers in draw order (later draws over earlier). Heat-map layers are named after the feature field they show.
const DEPTH: StringName = &"depth"
const SEDIMENT: StringName = &"sediment"
const ROCK: StringName = &"rock"
const TERRITORY: StringName = &"territory"
const CANDIDATES: StringName = &"candidates"
const CONTOURS: StringName = &"contours"
const PLACEMENTS: StringName = &"placements"
const MARKERS: StringName = &"markers"
const LANDFORM: StringName = &"landform"
const BIOME: StringName = &"biome"
## The shallow band (ground within the rules' band depth): the largest bank bright, other patches dim.
const SHALLOW: StringName = &"shallow"
## The network layout: every line a ribbon coloured and sized by gauge (a dead line dark, with a red cross at a
## break), a disc and post per junction sized by its kind, and a post at each power source.
const NETWORK: StringName = &"network"
## The rock formations (M36): each guide as a ribbon along its cliff face, with a tick out to the face's foot every
## [constant FORMATION_TICK_M] and a post at its first sample, numbered by its index in the output.
const FORMATIONS: StringName = &"formations"
const FORMATION_SWATCH: StringName = &"light_infra_red"
const FORMATION_TICK_SWATCH: StringName = &"light_work_white"
const FORMATION_WIDTH_M: float = 4.0
const FORMATION_TICK_M: float = 20.0
## A short post at every route marker of the network.
const ROUTE_MARKERS: StringName = &"route_markers"
## Palette swatch per line gauge (1 field, 2 trunk, 3 hub), and for a dead line.
const GAUGE_SWATCHES: Array[StringName] = [&"light_warn", &"sub_orange", &"life_magenta"]
const DEAD_SWATCH: StringName = &"info_black"
const BREAK_SWATCH: StringName = &"light_alarm"
## Width a line of each gauge is drawn at on the map (m): far wider than the cable, so it reads from above.
const GAUGE_WIDTH_M: Array[float] = [5.0, 8.0, 12.0]
const GAUGE_NAMES: Array[String] = ["field", "trunk", "hub"]
## Name and palette swatch per [enum NetworkJunction.Size] (field, trunk, hub, plant); a junction is drawn in the
## colour of the gauge it feeds.
const SIZE_NAMES: Array[String] = ["field", "trunk", "hub", "plant"]
const SIZE_SWATCHES: Array[StringName] = [&"light_warn", &"sub_orange", &"life_magenta", &"life_jade"]
## Not drawn by the model: the preview adds or frees the decorated tiles by this toggle.
const DECORATIONS: StringName = &"decorations"
## Not drawn by the model: the map view builds the whole dive (detail ground, decoration, network, structures) by this
## toggle, as the preview does (#2392). Off by default: it costs seconds a run.
const FULL_BUILD: StringName = &"full_build"
## Per-layer terrain weight overlays (mud, sand, gravel, rock, cliff rock), in [TerrainLayerWeights] order.
const WEIGHT_LAYERS: Array[StringName] = [&"weight_mud", &"weight_sand", &"weight_gravel", &"weight_rock", &"weight_cliff"]
## Palette swatch each weight overlay is drawn in.
const WEIGHT_SWATCHES: Array[StringName] = [&"floor_silt", &"floor_sand", &"flora_sage", &"floor_rock_light", &"sub_orange"]
const FEATURES: Array[StringName] = [&"cliff", &"vent", &"cave", &"chasm"]
const ORDER: Array[StringName] = [DEPTH, SEDIMENT, ROCK, LANDFORM, BIOME, SHALLOW, TERRITORY, &"cliff", &"vent", &"cave",
		&"chasm", &"weight_mud", &"weight_sand", &"weight_gravel", &"weight_rock", &"weight_cliff", CANDIDATES, CONTOURS,
		PLACEMENTS, MARKERS, FORMATIONS, NETWORK, ROUTE_MARKERS, DECORATIONS, FULL_BUILD]
## Layers drawn into the texture (the rest are line geometry).
const TEXTURED: Array[StringName] = [SEDIMENT, ROCK, LANDFORM, BIOME, SHALLOW, TERRITORY, &"cliff", &"vent", &"cave", &"chasm", &"weight_mud", &"weight_sand", &"weight_gravel", &"weight_rock", &"weight_cliff", CANDIDATES, CONTOURS]

## Distance at and beyond which a feature heat map fades to nothing (m).
const HEAT_RANGE_M: float = 300.0
## Sediment thinner than this counts as bare rock (m).
const ROCK_BELOW_M: float = 0.5
## Contour spacing (m).
const CONTOUR_SPACING_M: float = 25.0
const OVERLAY_ALPHA: float = 0.55
## Palette swatch per landform class, indexed by [LandformClasses] id.
const LANDFORM_SWATCHES: Array[StringName] = [&"floor_sand", &"sub_orange", &"light_warn", &"life_peach", &"life_coral",
		&"floor_rock_light", &"light_readout", &"flora_sage", &"env_teal", &"life_violet"]
## Swatches the biomes take in turn, by slot in the biome map.
const BIOME_SWATCHES: Array[StringName] = [&"floor_silt", &"life_magenta", &"floor_sand", &"light_alarm",
		&"floor_rock_light", &"flora_deep", &"life_jade", &"life_violet"]

var enabled: Dictionary = {DEPTH: true}


func is_on(layer: StringName) -> bool:
	return enabled.get(layer, false) as bool


func set_on(layer: StringName, on: bool) -> void:
	enabled[layer] = on


## Layers currently on that are drawn into the texture, in draw order.
func active_textured() -> Array[StringName]:
	var out: Array[StringName] = []
	for l: StringName in ORDER:
		if TEXTURED.has(l) and is_on(l):
			out.append(l)
	return out


func to_dict() -> Dictionary:
	var d: Dictionary = {}
	for l: StringName in ORDER:
		d[String(l)] = is_on(l)
	return d


## Restores toggles saved by [method to_dict]; unknown keys and non-bool values are ignored.
func from_dict(d: Dictionary) -> void:
	for l: StringName in ORDER:
		var v: Variant = d.get(String(l))
		if v is bool:
			enabled[l] = v


## Per-cell colours (row-major, one per cell, alpha 0 where the layer has nothing) for a textured layer.
## `candidate_mask` is the chosen station's mask, used by [constant CANDIDATES].
func cell_colors(layer: StringName, out: TerrainOutput, candidate_mask: PackedByteArray = PackedByteArray()) -> PackedColorArray:
	var n: int = out.height.size()
	var cols: PackedColorArray = PackedColorArray()
	cols.resize(n)
	cols.fill(Color.TRANSPARENT)
	match layer:
		SEDIMENT:
			if out.sediment != null:
				var hi: float = 0.0
				for v: float in out.sediment.data:
					hi = maxf(hi, v)
				var c: Color = Palette.main().color(&"floor_silt")
				for q: int in n:
					var t: float = 0.0 if hi <= 0.0 else clampf(out.sediment.data[q] / hi, 0.0, 1.0)
					cols[q] = Color(c, t * OVERLAY_ALPHA * 1.5)
		ROCK:
			if out.sediment != null:
				var rock: Color = Palette.main().color(&"floor_rock_light")
				var sand: Color = Palette.main().color(&"floor_sand")
				for q: int in n:
					cols[q] = Color(rock if out.sediment.data[q] < ROCK_BELOW_M else sand, OVERLAY_ALPHA)
		LANDFORM:
			var lf: PackedByteArray = out.landform_classes
			for q: int in mini(n, lf.size()):
				cols[q] = Color(Palette.main().color(LANDFORM_SWATCHES[mini(lf[q], LANDFORM_SWATCHES.size() - 1)]), OVERLAY_ALPHA)
		BIOME:
			var bm: BiomeMap.Result = out.biome_map
			if bm != null and not bm.ids.is_empty():
				for j: int in mini(bm.nz, out.height.nz):
					for i: int in mini(bm.nx, out.height.nx):
						cols[out.height.index(i, j)] = Color(Palette.main().color(biome_swatch(bm.dominant_slot(i, j))), OVERLAY_ALPHA)
		SHALLOW:
			var rules: ShallowRules = ShallowRules.new()
			var gate: ShallowGate.Result = ShallowGate.check(out.height, rules)
			var bank: Color = Palette.main().color(&"light_ok")
			var other: Color = Palette.main().color(&"light_warn")
			for q: int in n:
				if out.height.data[q] >= -rules.band_m:
					var in_bank: bool = q < gate.largest_mask.size() and gate.largest_mask[q] != 0
					cols[q] = Color(bank if in_bank else other, OVERLAY_ALPHA)
		TERRITORY:
			var c: Color = Palette.main().color(&"light_ok")
			for q: int in mini(n, out.territory.size()):
				if out.territory[q] != 0:
					cols[q] = Color(c, OVERLAY_ALPHA)
		CANDIDATES:
			var c: Color = Palette.main().color(&"light_warn")
			for q: int in mini(n, candidate_mask.size()):
				if candidate_mask[q] != 0:
					cols[q] = Color(c, OVERLAY_ALPHA)
		CONTOURS:
			var c: Color = Palette.main().color(&"info_black")
			var g: TerrainGrid = out.height
			for j: int in g.nz:
				for i: int in g.nx:
					if is_contour_cell(g, i, j, CONTOUR_SPACING_M):
						cols[g.index(i, j)] = Color(c, 0.8)
		&"weight_mud", &"weight_sand", &"weight_gravel", &"weight_rock", &"weight_cliff":
			var k: int = WEIGHT_LAYERS.find(layer)
			var wc: Color = Palette.main().color(WEIGHT_SWATCHES[k])
			var w: PackedFloat32Array = layer_weights(out)
			for q: int in mini(n, w.size() / TerrainLayerWeights.COUNT):
				cols[q] = Color(wc, w[q * TerrainLayerWeights.COUNT + k] * OVERLAY_ALPHA * 1.5)
		_:
			var field: TerrainGrid = out.features.get(layer) as TerrainGrid
			if field != null:
				for q: int in n:
					cols[q] = heat_color(field.data[q])
	return cols


## Five layer weights (mud, sand, gravel, rock, cliff rock; sum 1) for every cell, row-major, 5 floats per cell.
## Derived from slope and sediment depth the way the tile meshes derive them from the generator's fields: rock and
## cliff by slope, the rest flat sediment (mud where deep, sand where thin; bare rock below [constant ROCK_BELOW_M]).
static func layer_weights(out: TerrainOutput) -> PackedFloat32Array:
	var g: TerrainGrid = out.height
	var w: PackedFloat32Array = PackedFloat32Array()
	w.resize(g.size() * TerrainLayerWeights.COUNT)
	for j: int in g.nz:
		for i: int in g.nx:
			var q: int = g.index(i, j)
			var slope: float = TerrainLabHoverModel.slope_deg(g, i, j)
			var rock: float = smoothstep(34.0, 56.0, slope)
			var sed: float = out.sediment.data[q] if out.sediment != null else 0.0
			if sed < ROCK_BELOW_M:
				rock = maxf(rock, 0.6)
			var cw: PackedFloat32Array = TerrainLayerWeights.from_fields(rock, 0.0, 1.0 - rock,
					rock * smoothstep(28.0, 45.0, slope), sed)
			for k: int in TerrainLayerWeights.COUNT:
				w[q * TerrainLayerWeights.COUNT + k] = cw[k]
	return w


## Swatch name for the biome in a slot of the biome map.
static func biome_swatch(slot: int) -> StringName:
	return BIOME_SWATCHES[slot % BIOME_SWATCHES.size()]


## Legend rows for a layer: `label` and `color` per class or biome (empty for layers without a legend). The biome
## rows are those of the output's biome map.
func legend(layer: StringName, out: TerrainOutput = null) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if layer == LANDFORM:
		for k: int in LandformClasses.COUNT:
			rows.append({"label": String(LandformClasses.NAMES[k]), "color": Palette.main().color(LANDFORM_SWATCHES[k])})
	elif layer == BIOME and out != null and out.biome_map != null:
		for s: int in out.biome_map.ids.size():
			rows.append({"label": String(out.biome_map.ids[s]).replace("_", " "), "color": Palette.main().color(biome_swatch(s))})
	return rows


## Heat-map colour for a distance: opaque and hot at 0 m, fading to nothing at [constant HEAT_RANGE_M]; infinite
## (the map has none of the feature) and negative-free: anything at or past the range is transparent.
static func heat_color(dist_m: float) -> Color:
	if is_inf(dist_m) or is_nan(dist_m) or dist_m >= HEAT_RANGE_M:
		return Color.TRANSPARENT
	var t: float = clampf(dist_m / HEAT_RANGE_M, 0.0, 1.0)
	var hot: Color = Palette.main().color(&"light_alarm")
	var cool: Color = Palette.main().color(&"light_readout")
	return Color(hot.lerp(cool, t), (1.0 - t) * 0.85)


## True when a contour line (every `spacing` metres of height) passes between cell (i, j) and its +x or +z neighbour.
static func is_contour_cell(g: TerrainGrid, i: int, j: int, spacing: float) -> bool:
	var band: int = int(floor(g.get_cell(i, j) / spacing))
	if i + 1 < g.nx and int(floor(g.get_cell(i + 1, j) / spacing)) != band:
		return true
	if j + 1 < g.nz and int(floor(g.get_cell(i, j + 1) / spacing)) != band:
		return true
	return false


## The composite of every active textured layer over a transparent base, one pixel per cell.
func compose(out: TerrainOutput, candidate_mask: PackedByteArray = PackedByteArray()) -> Image:
	var g: TerrainGrid = out.height
	var img: Image = Image.create(g.nx, g.nz, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	for l: StringName in active_textured():
		var cols: PackedColorArray = cell_colors(l, out, candidate_mask)
		for j: int in g.nz:
			for i: int in g.nx:
				var c: Color = cols[g.index(i, j)]
				if c.a > 0.0:
					var below: Color = img.get_pixel(i, j)
					var a: float = c.a + below.a * (1.0 - c.a)
					var rgb: Color = (c * c.a + below * below.a * (1.0 - c.a)) / a if a > 0.0 else c
					img.set_pixel(i, j, Color(rgb.r, rgb.g, rgb.b, a))
	return img


## One footprint circle per placement: `id`, `center` (world x, y, z with y the pad level) and `radius` (m).
func footprint_circles(out: TerrainOutput) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var ids: Array = out.placements.keys()
	ids.sort()
	for id: Variant in ids:
		var p: TerrainPlacement.Placed = out.placements[id] as TerrainPlacement.Placed
		rows.append({"id": p.id, "center": Vector3(p.x, p.y, p.z), "radius": p.footprint_m})
	return rows


## The start point and apex seed as world positions: `kind` (&"start" or &"apex_seed") and `pos` (x, y, z).
## [member TerrainOutput.start] stores (x, z, y).
func markers(out: TerrainOutput) -> Array[Dictionary]:
	return [
		{"kind": &"start", "pos": Vector3(out.start.x, out.start.z, out.start.y)},
		{"kind": &"apex_seed", "pos": Vector3(out.apex_seed.x, out.apex_seed.z, out.apex_seed.y)},
	]


## Colour of a line of this gauge, live or dead.
static func line_color(gauge: int, live: bool) -> Color:
	if not live:
		return Palette.main().color(DEAD_SWATCH)
	return Palette.main().color(GAUGE_SWATCHES[clampi(gauge, 1, GAUGE_SWATCHES.size()) - 1])


## Name of a line gauge: field, trunk or hub.
static func gauge_name(gauge: int) -> String:
	return GAUGE_NAMES[clampi(gauge, 1, GAUGE_NAMES.size()) - 1]


## Length of a polyline (m).
static func polyline_length(pl: PackedVector3Array) -> float:
	var total: float = 0.0
	for i: int in range(pl.size() - 1):
		total += pl[i].distance_to(pl[i + 1])
	return total


## The point `distance` metres along a polyline (clamped to its ends).
static func point_along(pl: PackedVector3Array, distance: float) -> Vector3:
	if pl.is_empty():
		return Vector3.ZERO
	var left: float = maxf(distance, 0.0)
	for i: int in range(pl.size() - 1):
		var seg: float = pl[i].distance_to(pl[i + 1])
		if left <= seg and seg > 0.0:
			return pl[i].lerp(pl[i + 1], left / seg)
		left -= seg
	return pl[pl.size() - 1]


## One row per network line: `id`, `gauge`, `live`, `points` (its polyline, world m), `length` (m), `color`, and
## for a line with a break `break_pos` (world m). Empty when the run has no network.
func network_lines(out: TerrainOutput) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if out == null or out.network == null:
		return rows
	for l: NetworkLine in out.network.lines:
		var row: Dictionary = {"id": l.id, "gauge": l.gauge, "live": l.live, "points": l.polyline,
				"length": polyline_length(l.polyline), "color": line_color(l.gauge, l.live),
				"width": GAUGE_WIDTH_M[clampi(l.gauge, 1, GAUGE_WIDTH_M.size()) - 1]}
		if l.has_break():
			row["break_pos"] = point_along(l.polyline, l.break_at_m)
		rows.append(row)
	return rows


## One row per rock formation: `index`, `points` (the guide on the ground, world m), `ticks` (pairs of points, from
## the guide out to the face's foot), `length` and `drop` (median, m) and `color`.
func formation_rows(out: TerrainOutput, grid: TerrainGrid) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if out == null or grid == null:
		return rows
	var c: Color = Palette.main().color(FORMATION_SWATCH)
	for fm: RockFormations.Formation in out.formations:
		var pts: PackedVector3Array = PackedVector3Array()
		for p: Vector2 in fm.line:
			pts.append(Vector3(p.x, grid.sample(p.x, p.y), p.y))
		if fm.closed and not fm.line.is_empty():
			pts.append(pts[0])
		var ticks: PackedVector3Array = PackedVector3Array()
		var every: int = maxi(1, roundi(FORMATION_TICK_M / fm.step_m))
		for i: int in range(0, fm.size(), every):
			var f: Vector2 = fm.line[i] + fm.normal[i] * fm.foot_v[i]
			ticks.append(pts[i])
			ticks.append(Vector3(f.x, grid.sample(f.x, f.y), f.y))
		rows.append({"index": fm.index, "points": pts, "ticks": ticks, "length": fm.length_m(),
				"drop": fm.median_drop(), "color": c})
	return rows


## One row per junction: `id`, `size` ([enum NetworkJunction.Size]), `center` (world m), `radius` (its footprint,
## from `tuning`, or the defaults), `facing` (radians) and `color`.
func network_junctions(out: TerrainOutput, tuning: NetworkTuning = null) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if out == null or out.network == null:
		return rows
	var t: NetworkTuning = tuning if tuning != null else NetworkTuning.new()
	for j: NetworkJunction in out.network.junctions:
		var k: int = clampi(j.size as int, 0, SIZE_SWATCHES.size() - 1)
		rows.append({"id": j.id, "size": j.size, "center": j.position, "radius": t.footprint_for(k),
				"facing": j.facing, "color": Palette.main().color(SIZE_SWATCHES[k])})
	return rows


## One row per power source: `kind`, `pos` (world m), `junction` (the id it feeds) and `strength` (amperes).
func network_sources(out: TerrainOutput) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if out == null or out.network == null:
		return rows
	for s: NetworkSource in out.network.sources:
		rows.append({"kind": s.kind, "pos": s.position, "junction": s.junction_id, "strength": s.strength})
	return rows


## Every route marker of the network as `pos` (world m) and `live` (its line's state).
func route_markers(out: TerrainOutput) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if out == null or out.network == null:
		return rows
	for l: NetworkLine in out.network.lines:
		for m: Vector3 in l.markers:
			rows.append({"pos": m, "live": l.live})
	return rows


## A flat ribbon of `width` metres along a polyline, lifted by `lift`, as triangles appended to `verts` and `cols`.
static func add_ribbon(verts: PackedVector3Array, cols: PackedColorArray, pl: PackedVector3Array, width: float,
		lift: float, color: Color) -> void:
	var up: Vector3 = Vector3(0.0, lift, 0.0)
	for i: int in range(pl.size() - 1):
		var d: Vector2 = Vector2(pl[i + 1].x - pl[i].x, pl[i + 1].z - pl[i].z)
		if d.length() < 1.0e-4:
			continue
		var n: Vector2 = d.normalized().orthogonal() * width * 0.5
		var side: Vector3 = Vector3(n.x, 0.0, n.y)
		var a: Vector3 = pl[i] + up
		var b: Vector3 = pl[i + 1] + up
		for v: Vector3 in [a - side, a + side, b + side, a - side, b + side, b - side]:
			verts.append(v)
			cols.append(color)


## A flat disc of `radius` metres at `center`, lifted by `lift`, as triangles appended to `verts` and `cols`.
static func add_disc(verts: PackedVector3Array, cols: PackedColorArray, center: Vector3, radius: float, lift: float,
		color: Color, steps: int = 20) -> void:
	var c: Vector3 = center + Vector3(0.0, lift, 0.0)
	for k: int in steps:
		var a0: float = TAU * k / steps
		var a1: float = TAU * (k + 1) / steps
		for v: Vector3 in [c, c + Vector3(cos(a0), 0.0, sin(a0)) * radius, c + Vector3(cos(a1), 0.0, sin(a1)) * radius]:
			verts.append(v)
			cols.append(color)
