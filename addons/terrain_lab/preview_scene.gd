class_name TerrainLabPreviewScene
extends Node3D
## The Terrain Lab's preview: the lab's map as the game would show it, with the game's water pass, absorption, light
## presets and palette colours, and an orbit camera (middle-drag orbits, Shift+middle-drag pans, wheel zooms, F or double-click sets the
## pivot) that Tab swaps with a free-flying one (WASD moves, Q and E go down and up, Shift is fast, hold the
## right mouse button to look; Home resets). N switches between the day and night presets, B adds or frees the decorations, Escape quits. It reads the handoff the
## lab wrote ([TerrainLabPreviewLauncher]), runs the generator on it, and builds the dive's ground as the game does
## (#2390): a [TerrainSite] on the game's terrain material, its 2 m detail tiles filled in on the worker pool nearest
## the start first (the hint counts them), and the game's decoration streamed in around the orbit pivot (or the
## flying camera). No autoload is needed, and nothing in the game refers to this scene.

const FOV_DEG: float = 70.0
const HINT_ORBIT: String = "Orbit: middle-drag orbits, Shift+middle-drag pans, wheel zooms, F or double-click sets the pivot, Tab flies, Home resets, N day/night, B decorations, G Lab/full water, [ ] fog, - = darkening, Esc quits"
const HINT_FLY: String = "Fly: WASD moves, Q/E down/up, Shift fast, hold right mouse to look, Tab orbits, Home resets, N day/night, B decorations, G Lab/full water, [ ] fog, - = darkening, Esc quits"
const SKY_SHADER: Shader = preload("res://src/world/sky.gdshader")

## Handoff file to read; the launcher's by default.
var handoff_path: String = TerrainLabPreviewLauncher.HANDOFF_PATH
var config: TerrainConfiguration = null
var output: TerrainOutput = null
var camera_model: TerrainLabFlyCamera = TerrainLabFlyCamera.new()
var orbit_model: TerrainLabOrbitCamera = TerrainLabOrbitCamera.new()
## True while the orbit camera drives the view; false for the fly camera.
var orbit_mode: bool = true
var hint_label: Label
var _drag: bool = false
var camera: Camera3D
var world: Node3D
var sub_frame: SubFrame
var lighting: SurfaceLighting
var water_path: WaterPath
var water: TerrainLabWaterSettings = TerrainLabWaterSettings.new()
## Decoration is placed within this of the focus, the orbit pivot or the flying camera (m): the game's radius around the sub.
const DECORATION_RADIUS_M: float = 100.0
## The preview shows the whole map from above with a fraction of the game's fog, so the site culls no tile by distance.
const NO_CULL_M: float = 1.0e7
## Whether decoration is placed; B toggles it.
var decorations_on: bool = false
## The dive's ground, built as the game builds it.
var site: TerrainSite = null
## Whether to fill in the 2 m detail tiles. False keeps the macro ground: for tests about the camera or the handoff,
## which would otherwise pay the detail pass's whole-map preparation on every scene.
var detail: bool = true
var _progress: Vector2i = Vector2i(-1, -1)
## What went wrong, or "" when the scene built.
var problem: String = ""


func _ready() -> void:
	var c: TerrainConfiguration = TerrainLabPreviewLauncher.read_handoff(handoff_path)
	if c == null:
		problem = "No handoff at %s: launch the preview from the Terrain Lab." % handoff_path
		push_warning(problem)
		_add_label(problem)
		return
	build(c)


## Builds the whole scene from a configuration: generates the map, then the world, light and camera.
func build(c: TerrainConfiguration) -> void:
	config = c
	output = TerrainGenerator.generate(c.preset, c.stations, c.rules, c.seed_value, c.network)
	if output == null or output.height == null:
		problem = "The generator stopped at %s: no map to show." % (output.stopped_at if output != null else &"start")
		push_warning(problem)
		_add_label(problem)
		return
	world = Node3D.new()
	world.name = "World"
	add_child(world)
	site = TerrainSite.new()
	site.name = "Site"
	site.fog_distance = NO_CULL_M
	# Nothing in the preview collides, so only the tile under the focus gets a body.
	site.collision_range = 0.0
	site.decoration_radius = 0.0
	world.add_child(site)
	site.build(output)
	if detail:
		site.begin_detail(c.stations, c.preset, c.rules, c.seed_value)

	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky: Sky = Sky.new()
	var sky_mat: ShaderMaterial = ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_energy = 0.15
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	var env_node: WorldEnvironment = WorldEnvironment.new()
	env_node.environment = env
	add_child(env_node)

	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = FOV_DEG
	camera.far = 20000.0
	add_child(camera)

	# The sub frame stays at the identity: render space is world space. The water pass takes the hull out of the water
	# along each line of sight; here there is no hull, so its box is shrunk to nothing.
	sub_frame = SubFrame.new()
	sub_frame.name = "SubFrame"
	add_child(sub_frame)
	water_path = WaterPath.new()
	water_path.name = "WaterPath"
	water_path.sub_frame = sub_frame
	add_child(water_path)
	var quad: MeshInstance3D = water_path.get_child(0) as MeshInstance3D
	(quad.material_override as ShaderMaterial).set_shader_parameter(&"hull_half_extents", Vector3.ZERO)
	lighting = SurfaceLighting.new()
	lighting.name = "SurfaceLighting"
	lighting.environment_node = env_node
	lighting.sub_frame = sub_frame
	add_child(lighting)
	var layer: CanvasLayer = CanvasLayer.new()
	hint_label = Label.new()
	hint_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	hint_label.position += Vector2(16, -32)
	layer.add_child(hint_label)
	add_child(layer)
	if c.has_camera and c.camera_key == c.fingerprint():
		restore_camera()
	else:
		snap_camera()
	water.apply()
	_update_hint()
	set_decorations(c.decorations)


## Turns the site's decoration on (the game's props streamed in around the focus) or off (every prop freed).
func set_decorations(on: bool) -> void:
	decorations_on = on
	if site == null:
		return
	site.decoration_radius = DECORATION_RADIUS_M if on else 0.0
	focus_site()


## The point decoration is placed around: the orbit pivot, or the flying camera's position.
func focus_point() -> Vector3:
	return orbit_model.pivot if orbit_mode else camera_model.position


## Tells the site where the view is, as the game does each frame with the sub: decoration follows the focus.
func focus_site() -> void:
	if site != null and site.output != null:
		site.update_focus(focus_point(), [focus_point()] as Array[Vector3])


## Puts the camera in the map view's default view of the generated map.
func snap_camera() -> void:
	if output == null or output.height == null:
		return
	var g: TerrainGrid = output.height
	var lo: float = g.data[0]
	var hi: float = lo
	for v: float in g.data:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	var view: Dictionary = TerrainLabFlyCamera.default_view(g.width_m(), g.length_m(), lo, hi, FOV_DEG, 16.0 / 9.0)
	orbit_model.look_from(view["position"] as Vector3, view["target"] as Vector3)
	orbit_model.apply_to(camera_model)
	_apply_camera()


## Puts the camera where the handoff's stored camera left it (mode, pose and pivot).
func restore_camera() -> void:
	orbit_mode = config.camera_orbit
	orbit_model.pivot = config.camera_pivot
	orbit_model.yaw = config.camera_yaw
	orbit_model.pitch = config.camera_pitch
	orbit_model.distance = config.camera_distance
	camera_model.position = config.camera_fly_position
	camera_model.yaw = config.camera_fly_yaw
	camera_model.pitch = config.camera_fly_pitch
	_apply_camera()


## Writes the current camera into the handoff file, keyed to the configuration, so the next launch of the same
## configuration reopens here. OK, or an Error code.
func save_camera() -> Error:
	if config == null:
		return ERR_UNCONFIGURED
	config.has_camera = true
	config.camera_key = config.fingerprint()
	config.camera_orbit = orbit_mode
	config.camera_pivot = orbit_model.pivot
	config.camera_yaw = orbit_model.yaw
	config.camera_pitch = orbit_model.pitch
	config.camera_distance = orbit_model.distance
	config.camera_fly_position = camera_model.position
	config.camera_fly_yaw = camera_model.yaw
	config.camera_fly_pitch = camera_model.pitch
	return ResourceSaver.save(config, handoff_path)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_camera()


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
	if camera == null or output == null or output.height == null:
		return false
	var hit: Variant = TerrainLabHoverModel.pick(output.height, camera.project_ray_origin(pos), camera.project_ray_normal(pos))
	if hit == null:
		return false
	orbit_model.set_pivot(hit as Vector3)
	_apply_camera()
	return true


func _update_hint() -> void:
	if hint_label != null:
		hint_label.text = (HINT_ORBIT if orbit_mode else HINT_FLY) + " [" + water.summary() + "]" + detail_summary()


## " [detail 120/400]" while the detail tiles fill in, " [detail done]" once they are all in.
func detail_summary() -> String:
	if site == null:
		return ""
	var p: Vector2i = site.detail_progress()
	if p.y > 0 and p.x >= p.y:
		return " [detail done]"
	return " [detail %d/%d]" % [p.x, p.y]


## Switches between the game's day and night presets.
func toggle_night() -> void:
	DevSettings.night = not DevSettings.night


## Changes the water settings with `change` (a call on the model), then writes them to the globals and the hint.
func change_water(change: Callable) -> void:
	change.call()
	water.apply()
	_update_hint()


func _exit_tree() -> void:
	# The globals are the game's own: leave them at 1.0 when the preview goes.
	RenderingServer.global_shader_parameter_set(&"water_view_strength", 1.0)
	RenderingServer.global_shader_parameter_set(&"water_absorb_strength", 1.0)


func _apply_camera() -> void:
	if camera != null:
		camera.transform = orbit_model.transform() if orbit_mode else camera_model.transform()


func _add_label(text: String) -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	var label: Label = Label.new()
	label.text = text
	label.position = Vector2(16, 16)
	layer.add_child(label)
	add_child(layer)


func _unhandled_input(event: InputEvent) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb != null and orbit_mode:
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_drag = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_model.zoom(1.0)
			_apply_camera()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_model.zoom(-1.0)
			_apply_camera()
		elif mb.pressed and mb.double_click and mb.button_index == MOUSE_BUTTON_LEFT:
			set_pivot_at(mb.position)
	elif mb != null and mb.button_index == MOUSE_BUTTON_RIGHT:
		camera_model.set_look_held(mb.pressed)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if mb.pressed else Input.MOUSE_MODE_VISIBLE
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	if mm != null and orbit_mode and _drag:
		if mm.shift_pressed:
			orbit_model.pan(mm.relative, FOV_DEG, get_viewport().get_visible_rect().size.y)
		else:
			orbit_model.orbit(mm.relative)
		_apply_camera()
	elif mm != null and not orbit_mode and camera_model.look_held:
		camera_model.look(mm.relative)
		_apply_camera()
	var k: InputEventKey = event as InputEventKey
	if k != null and k.pressed and not k.echo:
		if k.keycode == KEY_N:
			toggle_night()
		elif k.keycode == KEY_B:
			set_decorations(not decorations_on)
		elif k.keycode == KEY_G:
			change_water(water.cycle)
		elif k.keycode == KEY_BRACKETLEFT:
			change_water(water.step_fog.bind(-1))
		elif k.keycode == KEY_BRACKETRIGHT:
			change_water(water.step_fog.bind(1))
		elif k.keycode == KEY_MINUS:
			change_water(water.step_darken.bind(-1))
		elif k.keycode == KEY_EQUAL:
			change_water(water.step_darken.bind(1))
		elif k.keycode == KEY_TAB:
			toggle_camera_mode()
		elif k.keycode == KEY_F and orbit_mode:
			set_pivot_at(get_viewport().get_mouse_position())
		elif k.keycode == KEY_HOME:
			snap_camera()
		elif k.keycode == KEY_ESCAPE:
			save_camera()
			get_tree().quit()


func _process(delta: float) -> void:
	if site != null:
		focus_site()
		var p: Vector2i = site.detail_progress()
		if p != _progress:
			_progress = p
			_update_hint()
	if orbit_mode or not camera_model.look_held:
		return
	var move: Vector3 = Vector3(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S)))
	camera_model.step(delta, move, Input.is_physical_key_pressed(KEY_SHIFT))
	_apply_camera()
