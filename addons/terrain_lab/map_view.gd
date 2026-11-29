@tool
class_name TerrainLabMapView
extends SubViewportContainer
## The Terrain Lab's centre 3D viewport: the macro grid as a plainly lit mesh with a depth tint, no water fog or
## colour. Fly camera: WASD to move (Q/E down/up, Shift for speed), hold the right mouse button to look. A new
## output resets the camera to the default view; the previous map stays, marked stale, until the next arrives.

const FOV_DEG: float = 60.0

var camera_model: TerrainLabFlyCamera = TerrainLabFlyCamera.new()
var stale: bool = false

var _viewport: SubViewport
var _camera: Camera3D
var _mesh_instance: MeshInstance3D
var _stale_label: Label
var _grid: TerrainGrid = null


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
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh_instance.material_override = mat
	_viewport.add_child(_mesh_instance)
	_stale_label = Label.new()
	_stale_label.text = "STALE: a newer map is on its way"
	_stale_label.visible = false
	_stale_label.position = Vector2(8, 8)
	add_child(_stale_label)
	_apply_camera()


## Shows a finished output: the map is replaced, it is no longer stale, and the camera snaps to the default view.
func show_output(out: TerrainOutput) -> void:
	if out == null or out.height == null:
		return
	_grid = out.height
	_mesh_instance.mesh = TerrainLabMesh.build(_grid)
	set_stale(false)
	snap_to_default()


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
	camera_model.snap_default(_grid.width_m(), _grid.length_m(), lo, hi, FOV_DEG, _aspect())
	_apply_camera()


func _aspect() -> float:
	var s: Vector2 = size
	return s.x / s.y if s.y > 1.0 else 16.0 / 9.0


func _apply_camera() -> void:
	_camera.transform = camera_model.transform()


func _gui_input(event: InputEvent) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_RIGHT:
		camera_model.set_look_held(mb.pressed)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if mb.pressed else Input.MOUSE_MODE_VISIBLE
		accept_event()
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	if mm != null and camera_model.look_held:
		camera_model.look(mm.relative)
		_apply_camera()
		accept_event()


func _process(delta: float) -> void:
	if not camera_model.look_held:
		return
	var move: Vector3 = Vector3(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S)))
	camera_model.step(delta, move, Input.is_physical_key_pressed(KEY_SHIFT))
	_apply_camera()
