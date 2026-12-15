@tool
class_name StationLabDrawing
extends RefCounted
## What the Station Lab draws for one trial, in world metres (x right, z down the screen): the terrain slice around
## the site as an image, the site circle, each structure's footprint (and a cantilever's overhang), a dock's approach,
## and the tunnels as routed (a link left unrouted as a straight line between its nearest sockets). Pure: no nodes, so the unit tests can check it. [StationLabSiteView] draws it.

## Palette swatch per structure kind.
const KIND_SWATCHES: Dictionary = {
	&"habitat": &"light_warn", &"lab": &"light_readout", &"maintenance": &"sub_aluminium", &"dock": &"sub_orange",
	&"reactor": &"light_alarm", &"mast": &"flora_sage", &"compact": &"life_violet",
}
## Ground colours from deep to high across the slice, and the swatches for contours, chasm reach and the approach.
const GROUND_SWATCHES: Array[StringName] = [&"env_abyss", &"floor_rock_light", &"floor_sand"]
const CONTOUR_SWATCH: StringName = &"info_black"
const FEATURE_SWATCH: StringName = &"env_water"
const APPROACH_SWATCH: StringName = &"light_ok"
const LINK_SWATCH: StringName = &"sub_aluminium"
## Contour spacing (m) and the image's resolution (m per pixel).
const CONTOUR_M: float = 2.0
const PIXEL_M: float = 1.0
## The slice reaches this far past the site circle (fraction of its radius).
const MARGIN: float = 0.35

## One structure as drawn.
class Shape:
	extends RefCounted
	var slot: StringName
	var structure: StringName
	var kind: StringName
	var rect: Rect2
	## Empty for a grounded shell.
	var overhang: Rect2
	var pad: bool
	var base_y: float


## One tunnel link: its routed path, or a straight line between the nearest sockets when it was not routed.
class Link:
	extends RefCounted
	var slot_a: StringName
	var slot_b: StringName
	## Socket to socket (m, x and z).
	var points: PackedVector2Array = PackedVector2Array()
	## Where its shafts stand.
	var shafts: PackedVector2Array = PackedVector2Array()
	var routed: bool
	var required: bool
	var length_m: float
	var max_length_m: float


var bounds: Rect2 = Rect2()
var site_centre: Vector2 = Vector2.ZERO
var site_radius: float = 0.0
var shapes: Array[Shape] = []
var approaches: Array[Rect2] = []
var links: Array[Link] = []
## The feature the recipe leans toward, drawn as its reach (empty for none).
var feature: StringName = &""
var feature_reach_m: float = 0.0
## Low and high ground over the slice (m).
var ground_lo: float = 0.0
var ground_hi: float = 0.0


## The drawing for [param trial] sited with [param siting]; empty bounds when the trial never reached siting.
static func of(trial: StationTrial, library: StructureLibrary, siting: SitingRules) -> StationLabDrawing:
	var d: StationLabDrawing = StationLabDrawing.new()
	if trial == null or trial.result == null:
		return d
	d.site_centre = Vector2(trial.site.x, trial.site.y)
	d.site_radius = trial.recipe.footprint_m
	var r: float = d.site_radius * (1.0 + MARGIN)
	d.bounds = Rect2(d.site_centre - Vector2(r, r), Vector2(r, r) * 2.0)
	for s: CompoundRecipe.Slot in trial.recipe.slots:
		if s.requirement.needs_feature != &"":
			d.feature = s.requirement.needs_feature
			d.feature_reach_m = s.requirement.needs_within_m
	var centres: Dictionary = {}
	for p: StationProgram.Placed in trial.result.program.structures:
		var def: StructureDef = library.structure(p.structure)
		if def == null:
			continue
		var c: Vector2 = Vector2(p.cell) * StationProgram.GRID_M
		var sh: Shape = Shape.new()
		sh.slot = p.slot
		sh.structure = p.structure
		sh.kind = def.kind
		sh.rect = StationSiter.footprint_rect(def, c, p.turns)
		sh.overhang = StationSiter.overhang_rect(def, c, p.turns)
		sh.pad = p.pad
		sh.base_y = p.base_cm / 100.0
		d.shapes.append(sh)
		centres[p.slot] = [def, c, p.turns]
		if not def.sockets_of(&"collar").is_empty() and def.kind == &"dock":
			d.approaches.append(StationSiter.approach_rect(def, c, p.turns, siting))
	for l: CompoundRecipe.Link in trial.recipe.links:
		if not centres.has(l.a) or not centres.has(l.b):
			continue
		var k: Link = Link.new()
		k.slot_a = l.a
		k.slot_b = l.b
		k.required = l.required
		k.max_length_m = l.max_length_m
		for t: StationProgram.Tunnel in trial.result.program.tunnels:
			if (t.a_slot == l.a and t.b_slot == l.b) or (t.a_slot == l.b and t.b_slot == l.a):
				k.points = t.path().sampled(1.0)
				k.shafts = t.shafts()
				k.length_m = t.length_m()
				k.routed = true
		if not k.routed:
			k.points = nearest_sockets(centres[l.a], centres[l.b])
			if k.points.is_empty():
				continue
			k.length_m = k.points[0].distance_to(k.points[1])
		d.links.append(k)
	return d


## The closest pair of tunnel sockets between two placed structures, each given as [def, centre, turns].
static func nearest_sockets(a: Array, b: Array) -> PackedVector2Array:
	var best: float = INF
	var out: PackedVector2Array = PackedVector2Array()
	var da: StructureDef = a[0]
	var db: StructureDef = b[0]
	for sa: StructureSocket in da.sockets_of(&"tunnel"):
		var pa: Vector2 = StationSiter.socket_world(da, a[1], a[2], sa)
		for sb: StructureSocket in db.sockets_of(&"tunnel"):
			var pb: Vector2 = StationSiter.socket_world(db, b[1], b[2], sb)
			if pa.distance_to(pb) < best:
				best = pa.distance_to(pb)
				out = PackedVector2Array([pa, pb])
	return out


## The terrain slice under [member bounds] as an image: ground shaded from low to high, the feature's reach tinted,
## contours every [constant CONTOUR_M]. Null when there is nothing to draw.
func ground_image(terrain: TerrainOutput) -> Image:
	if bounds.size == Vector2.ZERO or terrain == null or terrain.height == null:
		return null
	var w: int = maxi(1, int(bounds.size.x / PIXEL_M))
	var h: int = maxi(1, int(bounds.size.y / PIXEL_M))
	var heights: PackedFloat32Array = PackedFloat32Array()
	heights.resize(w * h)
	ground_lo = INF
	ground_hi = -INF
	for j: int in range(h):
		for i: int in range(w):
			var y: float = terrain.height.sample(bounds.position.x + (i + 0.5) * PIXEL_M, bounds.position.y + (j + 0.5) * PIXEL_M)
			heights[j * w + i] = y
			ground_lo = minf(ground_lo, y)
			ground_hi = maxf(ground_hi, y)
	var field: TerrainGrid = terrain.features.get(feature) as TerrainGrid if feature != &"" else null
	var pal: Palette = Palette.main()
	var ramp: Array[Color] = []
	for s: StringName in GROUND_SWATCHES:
		ramp.append(pal.color(s))
	var tint: Color = pal.color(FEATURE_SWATCH)
	var line: Color = pal.color(CONTOUR_SWATCH)
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	var span: float = maxf(ground_hi - ground_lo, 0.001)
	for j: int in range(h):
		for i: int in range(w):
			var y: float = heights[j * w + i]
			var c: Color = ramp_color(ramp, (y - ground_lo) / span)
			if field != null:
				var x: float = bounds.position.x + (i + 0.5) * PIXEL_M
				var z: float = bounds.position.y + (j + 0.5) * PIXEL_M
				if field.sample(x, z) <= feature_reach_m:
					c = c.lerp(tint, 0.35)
			if i > 0 and j > 0:
				var band: int = floori(y / CONTOUR_M)
				if band != floori(heights[j * w + i - 1] / CONTOUR_M) or band != floori(heights[(j - 1) * w + i] / CONTOUR_M):
					c = c.lerp(line, 0.45)
			img.set_pixel(i, j, c)
	return img


## A colour along [param ramp] at [param t] (0 to 1).
static func ramp_color(ramp: Array[Color], t: float) -> Color:
	var f: float = clampf(t, 0.0, 1.0) * (ramp.size() - 1)
	var k: int = mini(int(f), ramp.size() - 2)
	return ramp[k].lerp(ramp[k + 1], f - k)


## The palette swatch a kind is drawn in.
static func kind_swatch(kind: StringName) -> StringName:
	return KIND_SWATCHES.get(kind, &"sub_aluminium")
