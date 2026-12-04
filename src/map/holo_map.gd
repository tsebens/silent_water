class_name HoloMap
extends Node3D
## A 3D holographic chart projected above a table or pedestal: a scaled copy
## of the dive site's terrain with height contours, the sub, the objective,
## the crew's pins and sonar contacts ([MapModel]), and the hydrophone's
## listening cone. Everything is clipped to an elliptic cylinder standing on
## this node (local +Y up).
##
## Display model: a terrain relief. With [member relief] on (the default) the
## chart is a sheet of glowing [code]light_readout[/code] contours on a dark
## base, [member height] is the relief's full height (about 0.7 m on the map
## table, 6 cm on the pilot's disc), and pins and contacts are small glowing
## dots that sit at the height of the terrain they belong to. The
## outline is a disc or a D ([member d_shaped]) of [member clip_rx] x
## [member clip_rz]. Turn [member relief] off for the old tall volume.
##
## Two layouts:
## - heading-up (pilot map): centred on the sub, map turns so the bow points
##   away from the pilot
## - table (map table): north fixed to the table at [member table_rotation_deg];
##   pans and zooms (see [MapTable]); the sub arrow shows the heading

const SONAR_CONE_RANGE_M: float = 300.0
const SONAR_CONE_HALF_ANGLE_DEG: float = 30.0
## Vertical squash of the listening cone (a horizontal fan).
const CONE_FLATTEN: float = 0.25
## Heights of the table's floating text above the display base (display metres).
const READOUT_Y: float = 0.945
const CARD_Y: float = 0.665
## Room above the relief for dots, display metres.
const RELIEF_MARGIN: float = 0.02
const OUTLINE_SEGMENTS: int = 48

@export var game: Game
@export var heading_up: bool = true
## World metres per display metre (zoom). Bigger shows more.
@export var meters_per_unit: float = 240.0
@export var min_meters_per_unit: float = 80.0
@export var max_meters_per_unit: float = 2000.0
@export var clip_rx: float = 0.48
@export var clip_rz: float = 0.48
## Height of the display: the relief's full height, or the volume's.
@export var height: float = 0.03
## Draw a terrain relief on a dark base rather than a tall volume.
@export var relief: bool = true
## World metres of depth that [member height] spans (relief only). Deepest ground is about 520 m (MapPreset.depth_deep),
## so this spans it with a margin; anything below the floor is clipped away (#1729).
@export var relief_depth_m: float = 550.0
## World Y that sits on the base of the relief.
@export var relief_floor_y: float = -550.0
## World metres between major contour lines (full weight).
@export var contour_major_m: float = 25.0
## World metres between minor contour lines (half weight, fade when crowded).
@export var contour_minor_m: float = 5.0
## Draw a uniform field of points on the relief, so flat ground reads as a surface.
@export var stipple: bool = false
## Distance between stipple points in world metres (thinned where they would crowd on screen).
@export var stipple_spacing_m: float = 20.0
@export_range(0.0, 1.0) var stipple_strength: float = 0.8
## Outline is a D (flat edge at the back, -Z) rather than a full disc/ellipse.
@export var d_shaped: bool = false
## Normalised Z (of [member clip_rz]) of the D's flat edge.
@export var d_flat_z: float = -0.55
## Rotation of the chart on the table (degrees about +Y), table layout only.
@export var table_rotation_deg: float = 0.0
## Centre on the sub; otherwise centre on [member focus].
@export var follow_sub: bool = true
@export var marker_size: float = 0.03
## Draw the seabed network (traces, junction cubes, site glyphs) on the relief; see [NetworkBaseLayer].
@export var show_network: bool = true
## Draw the fading sonar-mark blobs ([member MapModel.marks]).
@export var show_marks: bool = false
## Blob radius for sonar marks (display metres).
@export var mark_blob_size: float = 0.035

## Off-map marker numbers: offset from the edge, glyph size, dimness.
@export var edge_tuning: EdgeMarkerTuning = preload("res://src/map/edge_marker_tuning.tres")

## Bind to the DISPLAYS power circuit. A suit display runs from the suit and turns this off.
@export var uses_display_power: bool = true

## When valid, returns the world point to centre on (a [Vector3]); takes precedence over
## [member follow_sub] and [member focus]. Unset (the default) leaves both unchanged.
var follow_world: Callable = Callable()

## World position at the centre of the display when not following the sub.
var focus: Vector3 = Vector3(0, -110, -200)

## False while the DISPLAYS circuit is unpowered: the hologram goes dark.
var powered: bool = true
var _content: Node3D
var _markers: Node3D
var _pins_root: Node3D
var _marks_root: Node3D
var _clock_marker: SurvivorClockMarker
var _network_layer: NetworkBaseLayer
var _contacts_layer: NetworkContactsLayer
var _readout_label: Label3D
var _card_label: Label3D
var _picture: NetworkPicture
var _materials: Array[ShaderMaterial] = []
var _terrain_built: bool = false
var _sub_arrow: MeshInstance3D
var _objective: MeshInstance3D
var _cone: MeshInstance3D
var _map_model: MapModel
var _base: MeshInstance3D
const WALL_ALPHA: float = 0.22
const WALL_RIM_STRENGTH: float = 0.45
var _cut_wall: HoloCutWall
var _map_bounds: Rect2 = Rect2()
var _bounds_output: Object = null
var _edge_mesh: Mesh
var _shader: Shader = preload("res://src/map/holo.gdshader")


func set_powered(on: bool) -> void:
	powered = on
	visible = on


func _ready() -> void:
	if uses_display_power:
		PowerSink.bind(self, PowerSystem.Circuit.DISPLAYS, set_powered)
	if game == null:
		var n: Node = get_parent()
		while n != null and not (n is Game):
			n = n.get_parent()
		game = n as Game
	_content = Node3D.new()
	_content.name = "Content"
	add_child(_content)
	_markers = Node3D.new()
	_markers.name = "Markers"
	add_child(_markers)
	_pins_root = Node3D.new()
	_markers.add_child(_pins_root)
	_marks_root = Node3D.new()
	_marks_root.name = "Marks"
	_markers.add_child(_marks_root)
	_clock_marker = SurvivorClockMarker.new()
	_clock_marker.name = "SurvivorClocks"
	_markers.add_child(_clock_marker)
	if relief:
		_build_base()
		_build_cut_wall()
	if show_network:
		_network_layer = NetworkBaseLayer.new()
		_network_layer.name = "NetworkBaseLayer"
		_network_layer.material_factory = func(c: Color) -> Material: return _holo_material(c, 0.9 if relief else 0.55, 0.0)
		add_child(_network_layer)
		_contacts_layer = NetworkContactsLayer.new()
		_contacts_layer.name = "NetworkContactsLayer"
		_contacts_layer.material_factory = func(c: Color) -> Material: return _holo_material(c, 0.9 if relief else 0.55, 0.0)
		add_child(_contacts_layer)
	if d_shaped:
		_build_readouts()
	_sub_arrow = _marker(_arrow_mesh(), readout_color().lightened(0.5), 0.5)
	_objective = _marker(_diamond_mesh(), Palette.main().color(&"light_marker"), 0.45)
	_cone = _marker(null, readout_color(), 0.05)
	_cone.visible = false


## Line and text colour of the chart: the palette's readout cyan.
static func readout_color() -> Color:
	return Palette.main().color(&"light_readout")


## Highest point of the relief above the display's base (display metres).
func relief_max_height() -> float:
	return relief_depth_m * _vertical_scale() if relief else height


func _vertical_scale() -> float:
	return height / relief_depth_m if relief_depth_m > 0.0 else 0.0


## Outline of the display in its local XZ plane, counter-clockwise from +X.
## A D keeps the ellipse but flattens the back to [param flat_z] (normalised).
static func outline(rx: float, rz: float, d: bool, flat_z: float, n: int = OUTLINE_SEGMENTS) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	for i: int in range(n):
		var a: float = TAU * float(i) / float(n)
		var zn: float = sin(a)
		if d:
			zn = maxf(zn, flat_z)
		pts.append(Vector2(cos(a) * rx, zn * rz))
	return pts


## The dark plate the contours sit on.
func _build_base() -> void:
	var pts: PackedVector2Array = outline(clip_rx, clip_rz, d_shaped, d_flat_z)
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var centre: Vector3 = Vector3.ZERO
	for i: int in range(pts.size()):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		st.add_vertex(centre)
		st.add_vertex(Vector3(b.x, 0, b.y))
		st.add_vertex(Vector3(a.x, 0, a.y))
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Palette.main().color(&"info_black")
	_base = MeshInstance3D.new()
	_base.name = "Base"
	_base.mesh = st.commit()
	_base.material_override = mat
	_base.position = Vector3(0, -0.001, 0)
	_base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_base)


## The relief's cut edge, or null when [member relief] is off.
func cut_wall() -> HoloCutWall:
	return _cut_wall


func _build_cut_wall() -> void:
	_cut_wall = HoloCutWall.new()
	_cut_wall.name = "CutWall"
	_cut_wall.material_override = _wall_material()
	_cut_wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_cut_wall)


## Display height of the relief above the terrain at display-local XZ [param p], from the site's height_at.
func _relief_height_at(p: Vector2) -> float:
	var site: Node = game.get_node_or_null("World/Site") if game != null else null
	if site == null or not site.has_method(&"height_at") or site.get(&"output") == null:
		return 0.0
	var w: Vector3 = to_world(Vector3(p.x, 0.0, p.y))
	var wy: float = float(site.call(&"height_at", w.x, w.z))
	return (wy - relief_floor_y) * _vertical_scale()


## Whether display-local XZ [param p] lies inside the display's outline.
func in_outline(p: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(p, outline(clip_rx, clip_rz, d_shaped, d_flat_z))


## Display height of the displayed relief surface at display-local XZ [param p] (display metres above the base),
## or NAN where there is no relief to show: relief off, no generated site yet, or [param p] outside the outline.
func relief_surface_height(p: Vector2) -> float:
	if not relief or not in_outline(p):
		return NAN
	var site: Node = game.get_node_or_null("World/Site") if game != null else null
	if site == null or not site.has_method(&"height_at") or site.get(&"output") == null:
		return NAN
	return _relief_height_at(p)


## Rebuilds the cut wall when the view centre, zoom or rotation moved (all of them are in the content transform).
func _sync_cut_wall() -> void:
	if _cut_wall == null or not _terrain_built:
		return
	if _cut_wall.is_current(_content.transform):
		return
	var pts: PackedVector2Array = outline(clip_rx * HoloCutWall.INSET, clip_rz * HoloCutWall.INSET, d_shaped, d_flat_z, HoloCutWall.SEGMENTS)
	pts = HoloCutWall.side_outline(pts, _map_poly_in_display(), clip_rx * HoloCutWall.INSET * TAU / float(HoloCutWall.SEGMENTS))
	_cut_wall.sync(_content.transform, pts, _relief_height_at)


## The map's bounds (the site's territory, cached per generated site) as a loop of display-local XZ points;
## empty when the site has no territory, which leaves the wall on the display outline.
func _map_poly_in_display() -> PackedVector2Array:
	var poly: PackedVector2Array = PackedVector2Array()
	var site: Node = game.get_node_or_null("World/Site") if game != null else null
	if site == null or site.get(&"output") == null or not site.has_method(&"territory_bounds"):
		return poly
	var out: Object = site.get(&"output") as Object
	if out != _bounds_output:
		_bounds_output = out
		_map_bounds = site.call(&"territory_bounds") as Rect2
	if _map_bounds.size.x <= 0.0 or _map_bounds.size.y <= 0.0:
		return poly
	var r: Rect2 = _map_bounds
	for c: Vector2 in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		var d: Vector3 = to_display(Vector3(c.x, 0.0, c.y))
		poly.append(Vector2(d.x, d.z))
	return poly


## The table's floating text: the network readout and the command card, on a
## plain node along the back edge of the relief. Built for the D-shaped table only.
func _build_readouts() -> void:
	var anchor: Node3D = Node3D.new()
	anchor.name = "Readouts"
	anchor.position = Vector3(0, 0, d_flat_z * clip_rz)
	add_child(anchor)
	_readout_label = Label3D.new()
	_readout_label.name = "NetworkReadout"
	_readout_label.pixel_size = 0.0008
	_readout_label.font_size = 48
	_readout_label.modulate = readout_color()
	_readout_label.shaded = false
	_readout_label.text = ""
	_readout_label.position = Vector3(0, READOUT_Y, 0)
	anchor.add_child(_readout_label)
	_card_label = Label3D.new()
	_card_label.name = "CommandCard"
	_card_label.pixel_size = 0.0006
	_card_label.font_size = 40
	_card_label.modulate = readout_color()
	_card_label.shaded = false
	_card_label.text = ""
	_card_label.position = Vector3(0, CARD_Y, 0)
	anchor.add_child(_card_label)


## World metres represented by one display metre, clamped to the zoom range.
func set_zoom(mpu: float) -> void:
	meters_per_unit = clampf(mpu, min_meters_per_unit, max_meters_per_unit)


## Display-local position (relative to this node) of a world point.
func to_display(world_p: Vector3) -> Vector3:
	return _content.transform * world_p


## World point at a display-local position.
func to_world(display_p: Vector3) -> Vector3:
	return _content.transform.affine_inverse() * display_p


## Rotation applied to world directions on this display (yaw only).
func display_basis() -> Basis:
	var b: Basis = Basis(Vector3.UP, deg_to_rad(table_rotation_deg))
	if heading_up and game != null:
		b = Basis(Vector3.UP, -_sub_yaw()) * b
	return b


func _process(_delta: float) -> void:
	if game == null:
		return
	if not _terrain_built:
		_build_terrain()
	if _map_model == null:
		_map_model = get_tree().get_first_node_in_group(&"map_model") as MapModel
		if _map_model != null:
			_map_model.changed.connect(_rebuild_pins)
			_map_model.marks_changed.connect(_rebuild_marks)
			_rebuild_marks()
			_rebuild_pins()
	var sub_pos: Vector3 = game.sub_frame.sub_transform.origin
	var center: Vector3 = view_center(sub_pos)
	var s: float = 1.0 / meters_per_unit
	var b: Basis = display_basis()
	if relief:
		# Flatten depth into the thin relief: Y is (depth - floor) squeezed to height.
		var vs: float = _vertical_scale()
		var flat: Vector3 = Vector3(center.x, 0.0, center.z)
		_content.transform = Transform3D(b.scaled(Vector3(s, vs, s)), Vector3(0, -relief_floor_y * vs, 0) - (b * flat) * s)
	else:
		_content.transform = Transform3D(b.scaled(Vector3.ONE * s), Vector3(0, height * 0.5, 0) - (b * center) * s)
	_sync_cut_wall()
	_sync_network()
	_update_clip()
	_update_markers(sub_pos)


## World point at the centre of the display this frame.
func view_center(sub_pos: Vector3) -> Vector3:
	if follow_world.is_valid():
		return follow_world.call() as Vector3
	return sub_pos if follow_sub else focus


## The survivor clocks drawn beside survivor markers.
func survivor_clocks() -> SurvivorClockMarker:
	return _clock_marker


## The network layer, or null when [member show_network] is off.
func network_layer() -> NetworkBaseLayer:
	return _network_layer


## Builds the layer from the dive's network record (rebuilt when a new seed replaces it) and positions it.
func _sync_network() -> void:
	if _network_layer == null:
		return
	var net: NetworkSystem = get_tree().get_first_node_in_group(NetworkSystem.GROUP) as NetworkSystem
	var rec: NetworkRecord = net.network_record() if net != null else null
	if rec != _network_layer.record():
		_network_layer.build(rec, _content)
	var pic: NetworkPicture = get_tree().get_first_node_in_group(NetworkPicture.GROUP) as NetworkPicture
	if pic != null and net != null:
		_network_layer.bind_overlay(pic, net)
	_network_layer.update_positions(to_display)
	_sync_contacts()


## The contacts layer, or null when [member show_network] is off.
func contacts_layer() -> NetworkContactsLayer:
	return _contacts_layer


## The network readout label, or null (pilot disc).
func readout_label() -> Label3D:
	return _readout_label


## The command card label, or null (pilot disc).
func command_card_label() -> Label3D:
	return _card_label


## Shows [param text] on the command card (empty clears it).
func set_command_card_text(text: String) -> void:
	if _card_label != null and _card_label.text != text:
		_card_label.text = text


## Binds the contacts layer to the dive's [NetworkPicture], positions it and refreshes the readout.
func _sync_contacts() -> void:
	if _contacts_layer == null:
		return
	if _picture == null:
		_picture = get_tree().get_first_node_in_group(NetworkPicture.GROUP) as NetworkPicture
		if _picture != null:
			_contacts_layer.bind(_picture)
	_contacts_layer.refresh()
	_contacts_layer.update_positions(to_display)
	if _readout_label != null:
		_readout_label.text = _contacts_layer.readout()


func _update_markers(sub_pos: Vector3) -> void:
	_sub_arrow.position = to_display(sub_pos)
	_sub_arrow.basis = Basis(Vector3.UP, _sub_yaw() + deg_to_rad(table_rotation_deg) - (_sub_yaw() if heading_up else 0.0))
	var target: Node3D = game.get_node_or_null("World/ScanTarget") as Node3D
	if target != null:
		_objective.position = to_display(target.position) + Vector3(0, marker_size * 1.5, 0)
	for pin_node: Node in _pins_root.get_children():
		var n3: Node3D = pin_node as Node3D
		_place_pin(n3 as MeshInstance3D)
	_update_marks()
	_clock_marker.update(get_tree().get_nodes_in_group(Survivor.GROUP), to_display)
	_update_cone(sub_pos)


## Placement of a world point on this display: [code]inside[/code], display-local [code]pos[/code] (with y) and
## outward [code]dir[/code] (XZ). Outside the outline it sits on the edge, at the relief height there ([EdgeMarker]).
func edge_placement(world_p: Vector3) -> Dictionary:
	var d: Vector3 = to_display(world_p)
	var r: Dictionary = EdgeMarker.place(clip_rx, clip_rz, d_shaped, d_flat_z, Vector2(d.x, d.z), edge_tuning.offset_m)
	if bool(r["inside"]):
		return {"inside": true, "pos": d, "dir": r["dir"]}
	var xz: Vector2 = r["pos"] as Vector2
	var edge: Vector2 = EdgeMarker.crossing(clip_rx, clip_rz, d_shaped, d_flat_z, Vector2(d.x, d.z))
	var y: float
	if relief:
		y = _relief_height_at(edge) + RELIEF_MARGIN * edge_tuning.lift
	else:
		y = clampf(d.y, 0.0, height)
	return {"inside": false, "pos": Vector3(xz.x, y, xz.y), "dir": r["dir"]}


## Positions a pin marker: at its spot, or on the edge with the chevron glyph pointing outward.
func _place_pin(mi: MeshInstance3D) -> void:
	var r: Dictionary = edge_placement(mi.get_meta(&"world") as Vector3)
	var edge: bool = not bool(r["inside"])
	mi.position = r["pos"] as Vector3
	if bool(mi.get_meta(&"edge", false)) != edge:
		mi.set_meta(&"edge", edge)
		var mat: ShaderMaterial = mi.material_override as ShaderMaterial
		var a: float = float(mi.get_meta(&"alpha"))
		if edge:
			mi.mesh = _edge_glyph()
			mat.set_shader_parameter(&"alpha", a * edge_tuning.dim)
		else:
			mi.mesh = mi.get_meta(&"normal_mesh") as Mesh
			mat.set_shader_parameter(&"alpha", a)
	if edge:
		var dir: Vector2 = r["dir"] as Vector2
		# The glyph's point is -Z; turn it to face along dir.
		mi.basis = Basis(Vector3.UP, atan2(-dir.x, -dir.y)).scaled(mi.scale)
	else:
		mi.basis = Basis.IDENTITY.scaled(mi.scale)


func _edge_glyph() -> Mesh:
	if _edge_mesh == null:
		_edge_mesh = EdgeMarker.chevron_mesh(edge_tuning.glyph_length_m, edge_tuning.glyph_width_m)
	return _edge_mesh


func _rebuild_marks() -> void:
	for c: Node in _marks_root.get_children():
		c.queue_free()
	if _map_model == null or not show_marks:
		return
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = mark_blob_size
	sphere.height = mark_blob_size * 2.0
	sphere.radial_segments = 12
	sphere.rings = 6
	for m: Dictionary in _map_model.marks:
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = sphere
		mi.material_override = _holo_material(MapModel.kind_color(MapModel.Kind.CONTACT), 0.0, 0.0)
		mi.set_meta(&"world", m["pos"] as Vector3)
		mi.set_meta(&"mark_id", int(m["id"]))
		_marks_root.add_child(mi)


## Fades and positions each blob; the brightest (newest) is the biggest.
func _update_marks() -> void:
	if _map_model == null or not show_marks:
		return
	var now: int = Time.get_ticks_msec()
	for node: Node in _marks_root.get_children():
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi == null or mi.is_queued_for_deletion():
			continue
		var id: int = int(mi.get_meta(&"mark_id"))
		var k: float = 0.0
		for m: Dictionary in _map_model.marks:
			if int(m["id"]) == id:
				k = MapModel.mark_intensity(MapModel.mark_age_s(m, now), _map_model.mark_fade_s)
				break
		mi.position = to_display(mi.get_meta(&"world") as Vector3)
		mi.scale = Vector3.ONE * lerpf(0.4, 1.0, k)
		(mi.material_override as ShaderMaterial).set_shader_parameter(&"alpha", 0.8 * k)


## The hydrophone's listening direction while someone is on sonar.
func _update_cone(sub_pos: Vector3) -> void:
	var sonar: SonarStation = get_tree().get_first_node_in_group(&"sonar") as SonarStation
	var manned: bool = sonar != null and sonar.headset != null and sonar.headset.state.holder != InteractableState.NO_HOLDER
	_cone.visible = manned
	if not manned:
		return
	var dir_world: Vector3 = SonarStation.bearing_to_world(game.sub_frame.sub_transform, sonar.bearing_deg())
	var dir: Vector3 = (display_basis() * dir_world).normalized()
	var length: float = SONAR_CONE_RANGE_M / meters_per_unit
	var mesh: CylinderMesh = _cone.mesh as CylinderMesh
	if mesh == null:
		mesh = CylinderMesh.new()
		mesh.top_radius = 0.0
		mesh.radial_segments = 16
		mesh.rings = 1
		_cone.mesh = mesh
	mesh.height = length
	mesh.bottom_radius = length * tan(deg_to_rad(SONAR_CONE_HALF_ANGLE_DEG))
	# Cylinder +Y is the apex end: point it back at the sub.
	var y: Vector3 = -dir
	var x: Vector3 = y.cross(Vector3.UP)
	if x.length_squared() < 1e-6:
		x = Vector3.RIGHT
	x = x.normalized()
	var z: Vector3 = x.cross(y).normalized()
	# The hydrophone has no vertical resolution: show a flattened fan.
	_cone.transform = Transform3D(Basis(x, y, z * CONE_FLATTEN), to_display(sub_pos) + dir * length * 0.5)


func _update_clip() -> void:
	var g: Transform3D = global_transform
	for m: ShaderMaterial in _materials:
		m.set_shader_parameter(&"clip_center", g.origin)
		m.set_shader_parameter(&"clip_up", g.basis.y.normalized())
		m.set_shader_parameter(&"clip_axis_x", g.basis.x.normalized())
		m.set_shader_parameter(&"clip_rx", clip_rx * g.basis.x.length())
		m.set_shader_parameter(&"clip_rz", clip_rz * g.basis.z.length())
		m.set_shader_parameter(&"clip_height", (height + (RELIEF_MARGIN if relief else 0.0)) * g.basis.y.length())
		m.set_shader_parameter(&"clip_flat_z", d_flat_z if d_shaped else -1.0)


## Copies the dive site's visible geometry, plus a faint water surface.
func _build_terrain() -> void:
	var site: Node3D = game.get_node_or_null("World/Site") as Node3D
	# Not yet generated (the loading screen is up): try again next time.
	if site == null or site.get(&"output") == null:
		return
	_terrain_built = true
	var mat: ShaderMaterial = _terrain_material()
	# The site offers a lighter surface for maps; the rest is copied as-is.
	if site.has_method(&"map_meshes"):
		for pair: Array in site.call(&"map_meshes"):
			var mi: MeshInstance3D = MeshInstance3D.new()
			mi.mesh = pair[0] as Mesh
			mi.transform = site.transform * (pair[1] as Transform3D)
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_content.add_child(mi)
	_copy_meshes(site, site.transform, mat)
	if relief:
		return
	var water: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(800, 1200)
	water.mesh = plane
	water.position = Vector3(0, 0, -200)
	water.material_override = _holo_material(Palette.main().color(&"env_water"), 0.02, 0.0)
	_content.add_child(water)


func _copy_meshes(node: Node, xform: Transform3D, mat: ShaderMaterial) -> void:
	for child: Node in node.get_children():
		var n3: Node3D = child as Node3D
		if n3 == null or n3.name == &"Terrain" or n3 is TerrainTile:
			continue  # The full-detail surface; maps use map_meshes().
		var t: Transform3D = xform * n3.transform
		var mi: MeshInstance3D = n3 as MeshInstance3D
		if mi != null and mi.mesh != null:
			var copy: MeshInstance3D = MeshInstance3D.new()
			copy.mesh = mi.mesh
			copy.material_override = mat
			copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			copy.transform = t
			_content.add_child(copy)
		_copy_meshes(n3, t, mat)


func _rebuild_pins() -> void:
	for c: Node in _pins_root.get_children():
		c.queue_free()
	if _map_model == null:
		return
	for p: Dictionary in _map_model.pins:
		var kind: int = int(p["kind"])
		var mesh: Mesh = _dot_mesh() if relief else (_ring_mesh() if kind == MapModel.Kind.CONTACT else _pin_mesh())
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = mesh
		mi.scale = Vector3.ONE * marker_size / 0.03
		var alpha: float = 0.9 if relief else 0.55
		mi.material_override = _holo_material(MapModel.kind_color(kind), alpha, 0.0)
		mi.set_meta(&"alpha", alpha)
		mi.set_meta(&"normal_mesh", mesh)
		mi.set_meta(&"world", p["pos"] as Vector3)
		mi.set_meta(&"pin_id", int(p["id"]))
		_pins_root.add_child(mi)


## Pin marker ids and display positions, for picking on the map table.
func pin_markers() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c: Node in _pins_root.get_children():
		if not c.is_queued_for_deletion():
			out.append(c as Node3D)
	return out


func _marker(mesh: Mesh, c: Color, a: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.scale = Vector3.ONE * marker_size / 0.03
	mi.material_override = _holo_material(c, a, 0.0)
	_markers.add_child(mi)
	return mi


func _terrain_material() -> ShaderMaterial:
	if not relief:
		return _holo_material(readout_color(), 0.025, 0.03)
	var vs: float = _vertical_scale()
	var m: ShaderMaterial = _holo_material(readout_color(), 0.0, maxf(contour_major_m, 0.0) * vs)
	m.set_shader_parameter(&"contour_minor", maxf(contour_minor_m, 0.0) * vs)
	# Lines fall on round world heights, not on multiples of the floor-relative height.
	m.set_shader_parameter(&"contour_offset", relief_floor_y * vs)
	m.set_shader_parameter(&"contour_strength", 0.9)
	m.set_shader_parameter(&"stipple_on", stipple)
	m.set_shader_parameter(&"stipple_spacing", stipple_spacing_m)
	m.set_shader_parameter(&"stipple_strength", stipple_strength)
	m.set_shader_parameter(&"edge_boost", 0.0)
	return m


## The cut wall's glass: a smooth translucent sheet in the readout colour, no contours or stipple, with a
## slightly brighter line where it meets the terrain.
func _wall_material() -> ShaderMaterial:
	var m: ShaderMaterial = _holo_material(readout_color(), WALL_ALPHA, 0.0)
	m.set_shader_parameter(&"contour_minor", 0.0)
	m.set_shader_parameter(&"stipple_on", false)
	m.set_shader_parameter(&"edge_boost", 0.0)
	m.set_shader_parameter(&"rim_strength", WALL_RIM_STRENGTH)
	m.set_shader_parameter(&"rim_width", maxf(height * 0.04, 0.002))
	return m


func _holo_material(c: Color, a: float, contour: float) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter(&"holo_color", c)
	m.set_shader_parameter(&"alpha", a)
	m.set_shader_parameter(&"contour_major", contour)
	m.set_shader_parameter(&"top_fade", 0.0 if relief else 1.0)
	_materials.append(m)
	return m


func _sub_yaw() -> float:
	var f: Vector3 = game.sub_frame.sub_transform.basis * Vector3.FORWARD
	return atan2(-f.x, -f.z)


static func _arrow_mesh() -> Mesh:
	var m: PrismMesh = PrismMesh.new()
	m.size = Vector3(0.03, 0.06, 0.012)
	# Lay the prism flat so its point is the bow (-Z).
	var st: SurfaceTool = SurfaceTool.new()
	st.append_from(m, 0, Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3.ZERO))
	return st.commit()


static func _diamond_mesh() -> Mesh:
	var m: SphereMesh = SphereMesh.new()
	m.radius = 0.018
	m.height = 0.05
	m.radial_segments = 4
	m.rings = 2
	return m


static func _pin_mesh() -> Mesh:
	var st: SurfaceTool = SurfaceTool.new()
	var stick: CylinderMesh = CylinderMesh.new()
	stick.top_radius = 0.002
	stick.bottom_radius = 0.002
	stick.height = 0.05
	st.append_from(stick, 0, Transform3D(Basis(), Vector3(0, 0.025, 0)))
	var head: SphereMesh = SphereMesh.new()
	head.radius = 0.008
	head.height = 0.016
	st.append_from(head, 0, Transform3D(Basis(), Vector3(0, 0.055, 0)))
	return st.commit()


## A small glowing dot: a pin or a contact on the relief.
static func _dot_mesh() -> Mesh:
	var m: SphereMesh = SphereMesh.new()
	m.radius = 0.006
	m.height = 0.012
	m.radial_segments = 10
	m.rings = 5
	return m


static func _ring_mesh() -> Mesh:
	var t: TorusMesh = TorusMesh.new()
	t.inner_radius = 0.016
	t.outer_radius = 0.02
	return t
