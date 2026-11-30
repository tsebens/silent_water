class_name NetworkBaseLayer
extends Node3D
## The seabed network drawn from a [NetworkRecord] on a [HoloMap]'s relief: a glowing trace along each line,
## a small cube per junction (sized by class) and a small glyph per site (by site type). It is always on and
## carries no live or dead state: it shows what is laid, not whether it works.
##
## Traces are one line mesh in world metres, put under the holo's content node so they follow its zoom, clip and
## relief. Cubes and glyphs are display-sized markers, repositioned with [method update_positions] like pins.

## Site types with a glyph. A site id that starts with one of these gets its glyph; anything else the generic one.
const SITE_TYPES: Array[StringName] = [&"sensor_array", &"deterrent_pylon", &"pylon", &"air_depot", &"drone_bay", &"research_station", &"lab"]
const GLYPH_GENERIC: StringName = &"generic"
## Cube edge (display metres) per [enum NetworkJunction.Size].
const CUBE_EDGE: Array[float] = [0.008, 0.012, 0.018]
## Glyph size (display metres).
const GLYPH_SIZE: float = 0.02
## Display-metre lift of the cubes and glyphs above the relief, so they sit on it.
const LIFT: float = 0.004
const TRACE_SWATCH: StringName = &"light_infra_amber"
const CUBE_SWATCH: StringName = &"light_infra_amber"
const GLYPH_SWATCH: StringName = &"light_infra_yellow"

## Makes the glowing material for a colour: (Color) -> Material. Set by the holo; a plain unshaded one otherwise.
var material_factory: Callable = Callable()

var _traces: MeshInstance3D = null
var _markers: Node3D = null
var _record: NetworkRecord = null


## Glyph id for a site id: the site type it starts with (the pylon types share one glyph).
static func glyph_for_site(site_id: StringName) -> StringName:
	var s: String = String(site_id)
	for t: StringName in SITE_TYPES:
		if s.begins_with(String(t)):
			return &"pylon" if t == &"deterrent_pylon" else t
	return GLYPH_GENERIC


static func trace_color() -> Color:
	return Palette.main().color(TRACE_SWATCH)


static func cube_color() -> Color:
	return Palette.main().color(CUBE_SWATCH)


static func glyph_color() -> Color:
	return Palette.main().color(GLYPH_SWATCH)


## The record this layer was built from, or null.
func record() -> NetworkRecord:
	return _record


## Rebuilds everything from [param rec]. [param content] is the node the traces live under (world-metre space);
## when null they stay on this layer.
func build(rec: NetworkRecord, content: Node3D = null) -> void:
	clear()
	_record = rec
	if rec == null:
		return
	_markers = Node3D.new()
	_markers.name = "Markers"
	add_child(_markers)
	_build_traces(rec, content if content != null else self)
	for j: NetworkJunction in rec.junctions:
		var mi: MeshInstance3D = _marker(_cube_mesh(CUBE_EDGE[clampi(j.size, 0, CUBE_EDGE.size() - 1)]), cube_color())
		mi.name = "Junction%d" % j.id
		mi.set_meta(&"world", j.position)
		mi.set_meta(&"junction_id", j.id)
	var per_junction: Dictionary = {}
	for site_id: Variant in rec.site_junctions:
		var jid: int = int(rec.site_junctions[site_id])
		var j: NetworkJunction = rec.junction(jid)
		if j == null:
			continue
		var n: int = int(per_junction.get(jid, 0))
		per_junction[jid] = n + 1
		var glyph: StringName = glyph_for_site(site_id as StringName)
		var mi: MeshInstance3D = _marker(glyph_mesh(glyph), glyph_color())
		mi.name = "Site_%s" % String(site_id)
		# Sites sharing a junction fan out a little so their glyphs do not stack (world metres).
		var a: float = float(n) * 2.4
		mi.set_meta(&"world", j.position + Vector3(cos(a), 0.0, sin(a)) * 18.0)
		mi.set_meta(&"site_id", site_id)
		mi.set_meta(&"glyph", glyph)


func clear() -> void:
	if _traces != null:
		_traces.queue_free()
		_traces = null
	if _markers != null:
		_markers.queue_free()
		_markers = null
	_record = null


## Positions the cubes and glyphs, given a world-to-display mapping.
func update_positions(to_display: Callable) -> void:
	if _markers == null:
		return
	for n: Node in _markers.get_children():
		var n3: Node3D = n as Node3D
		n3.position = (to_display.call(n3.get_meta(&"world") as Vector3) as Vector3) + Vector3(0, LIFT, 0)


func trace_instance() -> MeshInstance3D:
	return _traces


func junction_markers() -> Array[MeshInstance3D]:
	return _markers_with(&"junction_id")


func site_markers() -> Array[MeshInstance3D]:
	return _markers_with(&"site_id")


func _markers_with(key: StringName) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if _markers == null:
		return out
	for n: Node in _markers.get_children():
		if n.has_meta(key) and not n.is_queued_for_deletion():
			out.append(n as MeshInstance3D)
	return out


func _build_traces(rec: NetworkRecord, parent: Node3D) -> void:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var segments: int = 0
	for l: NetworkLine in rec.lines:
		for i: int in range(l.polyline.size() - 1):
			st.add_vertex(l.polyline[i])
			st.add_vertex(l.polyline[i + 1])
			segments += 1
	_traces = MeshInstance3D.new()
	_traces.name = "Traces"
	_traces.set_meta(&"line_count", rec.lines.size())
	_traces.set_meta(&"segments", segments)
	if segments > 0:
		_traces.mesh = st.commit()
	_traces.material_override = _material(trace_color())
	_traces.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(_traces)


func _marker(mesh: Mesh, c: Color) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _material(c)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_markers.add_child(mi)
	return mi


func _material(c: Color) -> Material:
	if material_factory.is_valid():
		return material_factory.call(c) as Material
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m


static func _cube_mesh(edge: float) -> Mesh:
	var m: BoxMesh = BoxMesh.new()
	m.size = Vector3.ONE * edge
	return m


## A small flat glyph per site type, lying on the relief (about [constant GLYPH_SIZE] across).
static func glyph_mesh(glyph: StringName) -> Mesh:
	var g: float = GLYPH_SIZE
	var t: float = g * 0.2
	var st: SurfaceTool = SurfaceTool.new()
	match glyph:
		&"sensor_array":  # a ring with a centre post
			_append(st, _ring(g * 0.5, g * 0.38), Transform3D.IDENTITY)
			_append(st, _box(t, t, t), Transform3D.IDENTITY)
		&"pylon":  # a tall thin post
			_append(st, _box(t, g, t), Transform3D(Basis(), Vector3(0, g * 0.5, 0)))
		&"air_depot":  # a flat disc
			var c: CylinderMesh = CylinderMesh.new()
			c.top_radius = g * 0.5
			c.bottom_radius = g * 0.5
			c.height = t
			c.radial_segments = 12
			_append(st, c, Transform3D.IDENTITY)
		&"drone_bay":  # a wide flat slab
			_append(st, _box(g, t, g * 0.55), Transform3D.IDENTITY)
		&"lab":  # a prism
			var p: PrismMesh = PrismMesh.new()
			p.size = Vector3(g * 0.8, g * 0.7, t * 2.0)
			_append(st, p, Transform3D.IDENTITY)
		&"research_station":  # a cross
			_append(st, _box(g, t, t), Transform3D.IDENTITY)
			_append(st, _box(t, t, g), Transform3D.IDENTITY)
			_append(st, _box(t * 1.5, t * 1.5, t * 1.5), Transform3D(Basis(), Vector3(0, t, 0)))
		_:
			_append(st, _box(g * 0.5, t, g * 0.5), Transform3D.IDENTITY)
	return st.commit()


static func _box(x: float, y: float, z: float) -> Mesh:
	var m: BoxMesh = BoxMesh.new()
	m.size = Vector3(x, y, z)
	return m


static func _ring(outer: float, inner: float) -> Mesh:
	var t: TorusMesh = TorusMesh.new()
	t.outer_radius = outer
	t.inner_radius = inner
	t.rings = 12
	t.ring_segments = 4
	return t


static func _append(st: SurfaceTool, mesh: Mesh, xf: Transform3D) -> void:
	st.append_from(mesh, 0, xf)
