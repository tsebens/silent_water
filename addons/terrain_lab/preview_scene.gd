class_name TerrainLabPreviewScene
extends Node3D
## The Terrain Lab's preview: the lab's map as the game would show it, with the game's water pass, absorption, light
## presets and palette colours, and a free-flying camera. WASD moves, Q and E go down and up, Shift is fast, hold the
## right mouse button to look, N switches between the day and night presets, Escape quits. It reads the handoff the
## lab wrote ([TerrainLabPreviewLauncher]), runs the generator on it, and draws the macro grid with the map-view mesh
## builder. The detail pass is not run. No autoload is needed, and nothing in the game refers to this scene.

const FOV_DEG: float = 70.0
const SKY_SHADER: Shader = preload("res://src/world/sky.gdshader")

## Handoff file to read; the launcher's by default.
var handoff_path: String = TerrainLabPreviewLauncher.HANDOFF_PATH
var config: TerrainConfiguration = null
var output: TerrainOutput = null
var camera_model: TerrainLabFlyCamera = TerrainLabFlyCamera.new()
var camera: Camera3D
var world: Node3D
var sub_frame: SubFrame
var lighting: SurfaceLighting
var water_path: WaterPath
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
	output = TerrainGenerator.generate(c.preset, c.stations, c.rules, c.seed_value)
	if output == null or output.height == null:
		problem = "The generator stopped at %s: no map to show." % (output.stopped_at if output != null else &"start")
		push_warning(problem)
		_add_label(problem)
		return
	world = Node3D.new()
	world.name = "World"
	add_child(world)
	var terrain: MeshInstance3D = MeshInstance3D.new()
	terrain.name = "Terrain"
	terrain.mesh = TerrainLabMesh.build(output.height)
	var mat: WorldRoleMaterial = WorldRoleMaterial.make(&"", 0.95)
	mat.vertex_color = true
	terrain.material_override = mat
	world.add_child(terrain)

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
	snap_camera()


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
	camera_model.snap_default(g.width_m(), g.length_m(), lo, hi, FOV_DEG, 16.0 / 9.0)
	_apply_camera()


## Switches between the game's day and night presets.
func toggle_night() -> void:
	DevSettings.night = not DevSettings.night


func _apply_camera() -> void:
	if camera != null:
		camera.transform = camera_model.transform()


func _add_label(text: String) -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	var label: Label = Label.new()
	label.text = text
	label.position = Vector2(16, 16)
	layer.add_child(label)
	add_child(layer)


func _unhandled_input(event: InputEvent) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_RIGHT:
		camera_model.set_look_held(mb.pressed)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if mb.pressed else Input.MOUSE_MODE_VISIBLE
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	if mm != null and camera_model.look_held:
		camera_model.look(mm.relative)
		_apply_camera()
	var k: InputEventKey = event as InputEventKey
	if k != null and k.pressed and not k.echo:
		if k.keycode == KEY_N:
			toggle_night()
		elif k.keycode == KEY_HOME:
			snap_camera()
		elif k.keycode == KEY_ESCAPE:
			get_tree().quit()


func _process(delta: float) -> void:
	if not camera_model.look_held:
		return
	var move: Vector3 = Vector3(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S)))
	camera_model.step(delta, move, Input.is_physical_key_pressed(KEY_SHIFT))
	_apply_camera()
