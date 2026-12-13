@tool
class_name TerrainLabMapView
extends SubViewportContainer
## The Terrain Lab's centre 3D viewport: the macro grid as a plainly lit mesh with a depth tint, no water fog or
## colour. Orbit camera by default (middle-drag orbits, Shift+middle-drag pans, wheel zooms, F or double-click sets
## the pivot); Tab swaps to the fly camera (WASD to move, Q/E down/up, Shift for speed, hold the right mouse button
## to look) and back, keeping the view. With the full-build layer on, the shown map is also built as a dive, as the
## preview builds it ([TerrainLabDiveBuild]): detail ground, decoration around the pivot, network and structures. A new output keeps the camera; only the first map, or one of a different size, snaps it to the default view (Alt+Home resets it by hand). The previous map stays, marked stale, until the next arrives.

const FOV_DEG: float = 60.0

## Network layer: how far a line is lifted off the ground so it does not z-fight (m), half the size of a break's
## cross (m), the post height of a field junction (a trunk is twice, a hub three times), and a route marker's post.
const LINE_LIFT_M: float = 1.5
const BREAK_CROSS_M: float = 8.0
const JUNCTION_POST_M: float = 25.0
const MARKER_POST_M: float = 6.0

const HINT_ORBIT: String = "Orbit: middle-drag orbits, Shift+middle-drag pans, wheel zooms, F or double-click sets the pivot, Tab flies, Alt+Home resets"
const HINT_FLY: String = "Fly: WASD moves, Q/E down/up, Shift fast, hold right mouse to look, Tab orbits, Alt+Home resets"

var camera_model: TerrainLabFlyCamera = TerrainLabFlyCamera.new()
var orbit_model: TerrainLabOrbitCamera = TerrainLabOrbitCamera.new()
## True while the orbit camera drives the view; false for the fly camera.
var orbit_mode: bool = true
var stale: bool = false
var layers: TerrainLabLayerModel = TerrainLabLayerModel.new()
## Fired with the readout text as the cursor moves over the map (or "" when it leaves).
signal hover_changed(text: String)
## Tuning the network layer reads junction footprints from (the lab's live one; the defaults when null).
var network_tuning: NetworkTuning = null
## The chosen station's candidate mask for the candidates layer (empty when none is chosen).
var candidate_mask: PackedByteArray = PackedByteArray()

var _viewport: SubViewport
var _camera: Camera3D
var _mesh_instance: MeshInstance3D
var _stale_label: Label
var _hint_label: Label
var _drag: bool = false
var _grid: TerrainGrid = null
## World size (m) of the map last shown.
var _shown_size: Vector2 = Vector2.ZERO
var _out: TerrainOutput = null
var _overlay: MeshInstance3D
var _overlay_mat: StandardMaterial3D
var _lines: MeshInstance3D
var _fills: MeshInstance3D
var _legend: VBoxContainer
## The full dive build (#2392) while the full-build layer is on and a map is shown; null otherwise.
var dive: TerrainLabDiveBuild = null
## The configuration the shown map was generated from (the full build needs its stations, preset and rules).
var _config: TerrainConfiguration = null


func _init() -> void:
	stretch = true
	focus_mode = Control.FOCUS_CLICK
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(320, 240)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	add_child(_viewport)
	_camera = Camera3D.new()
	_camera.fov = FOV_DEG
	_camera.far = 20000.0
	_viewport.add_child(_camera)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, 35.0, 0.0)
	_viewport.add_child(sun)
	var env: WorldEnvironment = WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Palette.main().color(&"sub_grey_dark")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Palette.main().color(&"sub_aluminium")
	env.environment.ambient_light_energy = 0.35
	_viewport.add_child(env)
	_mesh_instance = MeshInstance3D.new()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	_mesh_instance.material_override = mat
	_viewport.add_child(_mesh_instance)
	_overlay = MeshInstance3D.new()
	_overlay_mat = StandardMaterial3D.new()
	_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_overlay_mat.cull_mode = BaseMaterial3D.CULL_BACK
	_overlay_mat.render_priority = 1
	_overlay.material_override = _overlay_mat
	_overlay.position = Vector3(0.0, 0.3, 0.0)
	_viewport.add_child(_overlay)
	_lines = MeshInstance3D.new()
	var lmat: StandardMaterial3D = StandardMaterial3D.new()
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lmat.vertex_color_use_as_albedo = true
	lmat.no_depth_test = true
	_lines.material_override = lmat
	_viewport.add_child(_lines)
	_fills = MeshInstance3D.new()
	var fmat: StandardMaterial3D = StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.vertex_color_use_as_albedo = true
	fmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	fmat.no_depth_test = true
	fmat.render_priority = 2
	_fills.material_override = fmat
	_viewport.add_child(_fills)
	_stale_label = Label.new()
	_stale_label.text = "STALE: a newer map is on its way"
	_stale_label.visible = false
	_stale_label.position = Vector2(8, 8)
	add_child(_stale_label)
	_hint_label = Label.new()
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_hint_label.position += Vector2(8, -28)
	add_child(_hint_label)
	_update_hint()
	_legend = VBoxContainer.new()
	_legend.position = Vector2(8, 32)
	_legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_legend)
	_apply_camera()


## Shows a finished output: the map is replaced and it is no longer stale. The camera stays where it is, except for
## the first map and a map of a different size, which snap it to the default view.
func show_output(out: TerrainOutput, cfg: TerrainConfiguration = null) -> void:
	if out == null or out.height == null:
		return
	_config = cfg
	var map_size: Vector2 = Vector2(out.height.width_m(), out.height.length_m())
	var snap: bool = _grid == null or not map_size.is_equal_approx(_shown_size)
	_shown_size = map_size
	_grid = out.height
	_out = out
	_mesh_instance.mesh = TerrainLabMesh.build(_grid)
	_overlay.mesh = _mesh_instance.mesh
	refresh_layers()
	set_stale(false)
	if snap:
		snap_to_default()
	refresh_full_build(true)


## Builds the whole dive into the view as the preview does, or frees it, by the full-build layer; decoration follows
## the decorations layer. A new map ([param rebuild]) replaces a build still filling in. The macro mesh hides while
## the build stands, since the build has its own ground.
func refresh_full_build(rebuild: bool = false) -> void:
	var on: bool = layers.is_on(TerrainLabLayerModel.FULL_BUILD) and _out != null and _config != null
	if dive != null and (not on or rebuild):
		_free_dive()
	if on and dive == null:
		dive = TerrainLabDiveBuild.new()
		dive.name = "Dive"
		_viewport.add_child(dive)
		dive.build(_config, _out)
		# The game's material darkens ground by depth until deep ground is black; the Lab's light water keeps it
		# readable, as in the preview. The globals are shared, so the game's values come back with the build's end.
		TerrainLabWaterSettings.new().apply()
	if dive != null:
		dive.set_decorations(layers.is_on(TerrainLabLayerModel.DECORATIONS))
	_mesh_instance.visible = dive == null



## Redraws the overlay texture and line layers from the layer toggles. Call after a toggle or a new mask.
func refresh_layers() -> void:
	if _out == null:
		return
	var tex_layers: Array[StringName] = layers.active_textured()
	_overlay.visible = not tex_layers.is_empty()
	if _overlay.visible:
		_overlay_mat.albedo_texture = ImageTexture.create_from_image(layers.compose(_out, candidate_mask))
	_lines.mesh = _line_mesh()
	_fills.mesh = _fill_mesh()
	_refresh_legend()


## One swatch and name per class or biome of each legend layer that is on.
func _refresh_legend() -> void:
	for c: Node in _legend.get_children():
		_legend.remove_child(c)
		c.queue_free()
	for l: StringName in [TerrainLabLayerModel.LANDFORM, TerrainLabLayerModel.BIOME]:
		if not layers.is_on(l):
			continue
		for row: Dictionary in layers.legend(l, _out):
			var h: HBoxContainer = HBoxContainer.new()
			var sw: ColorRect = ColorRect.new()
			sw.custom_minimum_size = Vector2(14, 14)
			sw.color = row["color"] as Color
			h.add_child(sw)
			var lab: Label = Label.new()
			lab.text = row["label"] as String
			h.add_child(lab)
			_legend.add_child(h)


func _line_mesh() -> ArrayMesh:
	var pts: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	if layers.is_on(TerrainLabLayerModel.PLACEMENTS):
		var c: Color = Palette.main().color(&"sub_orange")
		for ring: Dictionary in layers.footprint_circles(_out):
			var ctr: Vector3 = ring["center"] as Vector3
			var r: float = ring["radius"] as float
			var steps: int = 48
			for k: int in steps:
				for a: float in [TAU * k / steps, TAU * (k + 1) / steps]:
					var x: float = ctr.x + cos(a) * r
					var z: float = ctr.z + sin(a) * r
					pts.append(Vector3(x, _grid.sample(x, z) + 1.0, z))
					cols.append(c)
			pts.append(ctr)
			pts.append(ctr + Vector3(0.0, 40.0, 0.0))
			cols.append(c)
			cols.append(c)
	if layers.is_on(TerrainLabLayerModel.MARKERS):
		for m: Dictionary in layers.markers(_out):
			var p: Vector3 = m["pos"] as Vector3
			var c: Color = Palette.main().color(&"light_ok" if m["kind"] == &"start" else &"light_marker")
			pts.append(p)
			pts.append(p + Vector3(0.0, 120.0, 0.0))
			cols.append(c)
			cols.append(c)
	if layers.is_on(TerrainLabLayerModel.FORMATIONS):
		var tc: Color = Palette.main().color(TerrainLabLayerModel.FORMATION_TICK_SWATCH)
		for row: Dictionary in layers.formation_rows(_out, _grid):
			var ticks: PackedVector3Array = row["ticks"] as PackedVector3Array
			for p: Vector3 in ticks:
				pts.append(p + Vector3(0.0, LINE_LIFT_M, 0.0))
				cols.append(tc)
			var first: Vector3 = (row["points"] as PackedVector3Array)[0]
			pts.append(first)
			pts.append(first + Vector3(0.0, MARKER_POST_M * 3.0, 0.0))
			cols.append(row["color"] as Color)
			cols.append(row["color"] as Color)
	if layers.is_on(TerrainLabLayerModel.NETWORK):
		_add_network(pts, cols)
	if layers.is_on(TerrainLabLayerModel.ROUTE_MARKERS):
		for m: Dictionary in layers.route_markers(_out):
			var p: Vector3 = m["pos"] as Vector3
			var c: Color = Palette.main().color(&"light_readout" if m["live"] else TerrainLabLayerModel.BREAK_SWATCH)
			pts.append(p)
			pts.append(p + Vector3(0.0, MARKER_POST_M, 0.0))
			cols.append(c)
			cols.append(c)
	var mesh: ArrayMesh = ArrayMesh.new()
	if pts.is_empty():
		return mesh
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pts
	arrays[Mesh.ARRAY_COLOR] = cols
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	return mesh


## The network layer's line geometry: a cross and post at each break, a post per junction (taller for a bigger one)
## with a tick along its facing, and a post at each power source. The lines and junction discs are [method _fill_mesh].
func _add_network(pts: PackedVector3Array, cols: PackedColorArray) -> void:
	var lift: Vector3 = Vector3(0.0, LINE_LIFT_M, 0.0)
	var bc: Color = Palette.main().color(TerrainLabLayerModel.BREAK_SWATCH)
	for row: Dictionary in layers.network_lines(_out):
		if not row.has("break_pos"):
			continue
		var b: Vector3 = (row["break_pos"] as Vector3) + lift
		for d: Vector3 in [Vector3(1.0, 0.0, 1.0), Vector3(1.0, 0.0, -1.0)]:
			pts.append(b - d * BREAK_CROSS_M)
			pts.append(b + d * BREAK_CROSS_M)
			cols.append(bc)
			cols.append(bc)
		pts.append(b)
		pts.append(b + Vector3(0.0, BREAK_CROSS_M * 3.0, 0.0))
		cols.append(bc)
		cols.append(bc)
	for j: Dictionary in layers.network_junctions(_out, network_tuning):
		var ctr: Vector3 = j["center"] as Vector3
		var c: Color = j["color"] as Color
		pts.append(ctr)
		pts.append(ctr + Vector3(0.0, JUNCTION_POST_M * float((j["size"] as int) + 1), 0.0))
		cols.append(c)
		cols.append(c)
		var f: float = j["facing"] as float
		pts.append(ctr + lift)
		pts.append(ctr + lift + Vector3(sin(f), 0.0, cos(f)) * (j["radius"] as float) * 2.5)
		cols.append(c)
		cols.append(c)
	var sc: Color = Palette.main().color(&"light_ok")
	for s: Dictionary in layers.network_sources(_out):
		var p: Vector3 = s["pos"] as Vector3
		pts.append(p)
		pts.append(p + Vector3(0.0, JUNCTION_POST_M * 4.0, 0.0))
		cols.append(sc)
		cols.append(sc)


## Filled geometry over the terrain: with the formations layer on, a ribbon along each guide; with the network layer
## on, a ribbon per line (width and colour by gauge, dark when dead) and a disc per junction over its footprint.
func _fill_mesh() -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	if layers.is_on(TerrainLabLayerModel.FORMATIONS):
		for row: Dictionary in layers.formation_rows(_out, _grid):
			TerrainLabLayerModel.add_ribbon(verts, cols, row["points"] as PackedVector3Array,
					TerrainLabLayerModel.FORMATION_WIDTH_M, LINE_LIFT_M, row["color"] as Color)
	if layers.is_on(TerrainLabLayerModel.NETWORK):
		for row: Dictionary in layers.network_lines(_out):
			TerrainLabLayerModel.add_ribbon(verts, cols, row["points"] as PackedVector3Array, row["width"] as float,
					LINE_LIFT_M, row["color"] as Color)
		for j: Dictionary in layers.network_junctions(_out, network_tuning):
			TerrainLabLayerModel.add_disc(verts, cols, j["center"] as Vector3, j["radius"] as float, LINE_LIFT_M + 0.5,
					j["color"] as Color)
	var mesh: ArrayMesh = ArrayMesh.new()
	if verts.is_empty():
		return mesh
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The readout under a viewport position, as the model's dictionary ({"inside": false} with no map or a miss).
func readout_at(pos: Vector2) -> Dictionary:
	if _out == null:
		return {"inside": false}
	var hit: Variant = TerrainLabHoverModel.pick(_grid, _camera.project_ray_origin(pos), _camera.project_ray_normal(pos))
	if hit == null:
		return {"inside": false}
	return TerrainLabHoverModel.read(_out, (hit as Vector3).x, (hit as Vector3).z)


## Marks the shown map stale (or fresh). Never moves the camera.
func set_stale(value: bool) -> void:
	stale = value
	_stale_label.visible = value


func snap_to_default() -> void:
	if _grid == null:
		return
	var lo: float = _grid.data[0]
	var hi: float = lo
	for v: float in _grid.data:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	var view: Dictionary = TerrainLabFlyCamera.default_view(_grid.width_m(), _grid.length_m(), lo, hi, FOV_DEG, _aspect())
	orbit_model.look_from(view["position"] as Vector3, view["target"] as Vector3)
	orbit_model.apply_to(camera_model)
	_apply_camera()


## Swaps between the orbit and fly cameras; the view stays where it is.
func toggle_camera_mode() -> void:
	if orbit_mode:
		orbit_model.apply_to(camera_model)
	else:
		orbit_model.adopt(camera_model)
	orbit_mode = not orbit_mode
	_update_hint()
	_apply_camera()


## Puts the orbit pivot on the terrain under a viewport position. False when the ray misses the map.
func set_pivot_at(pos: Vector2) -> bool:
	if _grid == null:
		return false
	var hit: Variant = TerrainLabHoverModel.pick(_grid, _camera.project_ray_origin(pos), _camera.project_ray_normal(pos))
	if hit == null:
		return false
	orbit_model.set_pivot(hit as Vector3)
	_apply_camera()
	return true


func _update_hint() -> void:
	_hint_label.text = HINT_ORBIT if orbit_mode else HINT_FLY


func _aspect() -> float:
	var s: Vector2 = size
	return s.x / s.y if s.y > 1.0 else 16.0 / 9.0


func _apply_camera() -> void:
	_camera.transform = orbit_model.transform() if orbit_mode else camera_model.transform()


func _gui_input(event: InputEvent) -> void:
	var k: InputEventKey = event as InputEventKey
	if k != null and k.pressed and not k.echo:
		if k.keycode == KEY_TAB:
			toggle_camera_mode()
			accept_event()
		elif k.keycode == KEY_F and orbit_mode:
			set_pivot_at(get_local_mouse_position())
			accept_event()
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb != null and orbit_mode:
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_drag = mb.pressed
			accept_event()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_model.zoom(1.0)
			_apply_camera()
			accept_event()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_model.zoom(-1.0)
			_apply_camera()
			accept_event()
		elif mb.pressed and mb.double_click and mb.button_index == MOUSE_BUTTON_LEFT:
			set_pivot_at(mb.position)
			accept_event()
	elif mb != null and mb.button_index == MOUSE_BUTTON_RIGHT:
		camera_model.set_look_held(mb.pressed)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if mb.pressed else Input.MOUSE_MODE_VISIBLE
		accept_event()
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	if mm != null and orbit_mode and _drag:
		if mm.shift_pressed:
			orbit_model.pan(mm.relative, FOV_DEG, size.y)
		else:
			orbit_model.orbit(mm.relative)
		_apply_camera()
		accept_event()
	elif mm != null and not orbit_mode and camera_model.look_held:
		camera_model.look(mm.relative)
		_apply_camera()
		accept_event()
	elif mm != null:
		hover_changed.emit(TerrainLabHoverModel.describe(readout_at(mm.position)))


## A build's worker jobs must not outlive the view (the plugin disabled, the editor closing).
func _exit_tree() -> void:
	if dive != null:
		_free_dive()


## Frees the build, waiting out its worker jobs, and gives the water globals back their game values.
func _free_dive() -> void:
	dive.clear()
	if dive.get_parent() != null:
		dive.get_parent().remove_child(dive)
	dive.free()
	dive = null
	RenderingServer.global_shader_parameter_set(&"water_view_strength", 1.0)
	RenderingServer.global_shader_parameter_set(&"water_absorb_strength", 1.0)


func _process(delta: float) -> void:
	if dive != null:
		# In the editor the build's site gets no frames of its own (not a tool script).
		if Engine.is_editor_hint():
			dive.step()
		dive.focus(orbit_model.pivot if orbit_mode else camera_model.position)
	if orbit_mode or not camera_model.look_held:
		return
	var move: Vector3 = Vector3(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S)))
	camera_model.step(delta, move, Input.is_physical_key_pressed(KEY_SHIFT))
	_apply_camera()
