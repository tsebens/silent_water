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
const CUBE_EDGE: Array[float] = [0.008, 0.012, 0.018, 0.022]
## Glyph size (display metres).
const GLYPH_SIZE: float = 0.02
## Display-metre lift of the cubes and glyphs above the relief, so they sit on it.
const LIFT: float = 0.004
const TRACE_SWATCH: StringName = &"light_infra_amber"
const CUBE_SWATCH: StringName = &"light_infra_amber"
const GLYPH_SWATCH: StringName = &"light_infra_yellow"
const OVERLAY_TUNING_PATH: String = "res://src/map/network_overlay_tuning.tres"

## Makes the glowing material for a colour: (Color) -> Material. Set by the holo; a plain unshaded one otherwise.
var material_factory: Callable = Callable()

## Connected/not-connected overlay numbers.
var tuning: NetworkOverlayTuning = load(OVERLAY_TUNING_PATH) as NetworkOverlayTuning

var _traces: MeshInstance3D = null
## Overlay trace meshes (connected lines, not-connected lines); the base mesh is hidden while the overlay is on.
var _traces_on: MeshInstance3D = null
var _traces_off: MeshInstance3D = null
var _trace_parent: Node3D = null
var _picture: NetworkPicture = null
var _net: NetworkSystem = null
var _graph: NetworkGraph = null
var _overlay_active: bool = false
var _markers: Node3D = null
var _record: NetworkRecord = null
## Packets and flashes on the connected subnetwork, and the multimesh that draws the packets.
var packets: NetworkPackets = null
var _packet_draw: MultiMeshInstance3D = null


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
	_trace_parent = content if content != null else self
	_build_traces(rec, _trace_parent)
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
	refresh_overlay()


func clear() -> void:
	if _packet_draw != null:
		_packet_draw.queue_free()
		_packet_draw = null
	if packets != null:
		packets.clear()
	for t: MeshInstance3D in [_traces, _traces_on, _traces_off]:
		if t != null:
			t.queue_free()
	_traces = null
	_traces_on = null
	_traces_off = null
	_overlay_active = false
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


## Follow [param picture] (live or not) and [param net]'s graph from now on. Either may be null (base colours).
func bind_overlay(picture: NetworkPicture, net: NetworkSystem) -> void:
	var g: NetworkGraph = net.graph if net != null else null
	if picture == _picture and net == _net and g == _graph:
		return
	if _picture != picture:
		if _picture != null and _picture.changed.is_connected(refresh_overlay):
			_picture.changed.disconnect(refresh_overlay)
		_picture = picture
		if _picture != null:
			_picture.changed.connect(refresh_overlay)
	_net = net
	_watch_graph(net.graph if net != null else null)
	refresh_overlay()


func _watch_graph(g: NetworkGraph) -> void:
	if g == _graph:
		return
	if _graph != null and _graph.changed.is_connected(_on_graph_changed):
		_graph.changed.disconnect(_on_graph_changed)
	_graph = g
	if _graph != null:
		_graph.changed.connect(_on_graph_changed)


func _on_graph_changed() -> void:
	if _overlay_active:
		refresh_overlay()


## True while the overlay is showing connected / not-connected colours (a live picture is bound).
func overlay_active() -> bool:
	return _overlay_active


## Subnetwork the sub is on while the picture is live, else -1.
func _sub() -> int:
	if _picture == null or _net == null or not _picture.is_live():
		return -1
	_watch_graph(_net.graph)
	return _net.connection.subnetwork(_graph)


func _members_set(sub: int) -> Dictionary:
	var d: Dictionary = {}
	if _graph != null:
		for id: int in _graph.members(sub):
			d[id] = true
	return d


## True when junction [param id] is on the sub's subnetwork (false when no picture is live).
func junction_connected(id: int) -> bool:
	var sub: int = _sub()
	return sub >= 0 and _graph.subnetwork_of(id) == sub


## True when line [param id] is intact and both its ends are on the sub's subnetwork.
func line_connected(id: int) -> bool:
	var sub: int = _sub()
	if sub < 0 or _record == null:
		return false
	return _line_state(_record.line(id), _members_set(sub))


func _line_state(l: NetworkLine, members: Dictionary) -> bool:
	return l != null and members.has(l.from_junction) and members.has(l.to_junction) and _graph.is_line_live(l.id)


## True when site [param id]'s junction is on the sub's subnetwork.
func site_connected(id: Variant) -> bool:
	if _record == null or not _record.site_junctions.has(id):
		return false
	return junction_connected(int(_record.site_junctions[id]))


## Recolours every trace, cube and glyph: connected / not-connected while the picture is live, base otherwise.
func refresh_overlay() -> void:
	if _record == null:
		return
	var sub: int = _sub()
	_overlay_active = sub >= 0
	if _traces != null:
		_traces.visible = not _overlay_active
	if _traces_on != null:
		_traces_on.queue_free()
		_traces_on = null
	if _traces_off != null:
		_traces_off.queue_free()
		_traces_off = null
	var members: Dictionary = _members_set(sub) if _overlay_active else {}
	if _overlay_active and _trace_parent != null:
		var lc: Color = tuning.base_color(tuning.line_swatch)
		_traces_on = _line_mesh(_record, members, true, tuning.connected_color(lc), "TracesConnected")
		_traces_off = _line_mesh(_record, members, false, tuning.not_connected_color(lc), "TracesNotConnected")
	if packets == null:
		packets = NetworkPackets.new(tuning, 7)
	packets.tuning = tuning
	if _overlay_active:
		packets.retarget(_record, _graph, _net.connection.junction_id, members)
	else:
		packets.clear()
	_draw_packets()
	if _markers == null:
		return
	for n: Node in _markers.get_children():
		var mi: MeshInstance3D = n as MeshInstance3D
		var base: Color
		var on: bool = false
		if mi.has_meta(&"junction_id"):
			base = tuning.base_color(tuning.junction_swatch)
			on = _overlay_active and _graph.subnetwork_of(int(mi.get_meta(&"junction_id"))) == sub
		else:
			base = tuning.base_color(tuning.site_swatch)
			on = _overlay_active and members.has(int(_record.site_junctions.get(mi.get_meta(&"site_id"), -1)))
		var c: Color = base
		if _overlay_active:
			c = tuning.connected_color(base) if on else tuning.not_connected_color(base)
		mi.material_override = _material(c)
		mi.set_meta(&"connected", on)
		mi.set_meta(&"flashing", false)


func _process(delta: float) -> void:
	step(delta)


## Advances the packets and flashes by [param dt] seconds and redraws them.
func step(dt: float) -> void:
	if packets == null or not _overlay_active:
		return
	if _trace_parent != null and _trace_parent.scale.x > 0.0001:
		packets.world_per_display = 1.0 / _trace_parent.scale.x
	packets.step(dt)
	_draw_packets()
	for mi: MeshInstance3D in junction_markers():
		if not bool(mi.get_meta(&"connected")):
			continue
		var id: int = int(mi.get_meta(&"junction_id"))
		var f: bool = packets.flash_left(id) > 0.0
		if f == bool(mi.get_meta(&"flashing")):
			continue
		var c: Color = tuning.connected_color(tuning.base_color(tuning.junction_swatch))
		mi.material_override = _material(tuning.flash_color(c) if f else c)
		mi.set_meta(&"flashing", f)


func _draw_packets() -> void:
	if packets == null or not _overlay_active or _trace_parent == null:
		if _packet_draw != null:
			_packet_draw.visible = false
		return
	var pos: Array[Dictionary] = packets.positions()
	if _packet_draw == null:
		_packet_draw = MultiMeshInstance3D.new()
		_packet_draw.name = "Packets"
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = BoxMesh.new()
		_packet_draw.multimesh = mm
		_packet_draw.material_override = _material(tuning.packet_color())
		_packet_draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_trace_parent.add_child(_packet_draw)
	_packet_draw.visible = true
	var edge: float = tuning.packet_size * packets.world_per_display
	var m: MultiMesh = _packet_draw.multimesh
	(m.mesh as BoxMesh).size = Vector3.ONE * edge
	m.instance_count = pos.size()
	for i: int in range(pos.size()):
		m.set_instance_transform(i, Transform3D(Basis(), pos[i].position as Vector3))


## Colour a marker currently shows.
func marker_color(mi: MeshInstance3D) -> Color:
	return (mi.material_override as StandardMaterial3D).albedo_color


func _line_mesh(rec: NetworkRecord, members: Dictionary, want: bool, c: Color, node_name: String) -> MeshInstance3D:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var segments: int = 0
	for l: NetworkLine in rec.lines:
		if _line_state(l, members) != want:
			continue
		for i: int in range(l.polyline.size() - 1):
			st.add_vertex(l.polyline[i])
			st.add_vertex(l.polyline[i + 1])
			segments += 1
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	mi.set_meta(&"segments", segments)
	if segments > 0:
		mi.mesh = st.commit()
	mi.material_override = _material(c)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trace_parent.add_child(mi)
	return mi


## Trace mesh of the lines on the sub's subnetwork, or null while the overlay is off.
func connected_traces() -> MeshInstance3D:
	return _traces_on


## Trace mesh of the lines off it, or null while the overlay is off.
func not_connected_traces() -> MeshInstance3D:
	return _traces_off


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
