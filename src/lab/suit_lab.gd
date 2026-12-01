class_name SuitLab
extends Node3D
## Lab scene: a greybox diver walks and hops a patch of seabed in first person through the
## helmet frame, with a panel for live tuning. O swaps to the shared demo camera as observer.
## WASD walk, Q/E or arrows turn, Space upward burst, F forward burst, R reset.
## The diver runs on a copy of the preset, so the panel never edits the saved resource
## until it is told to save.

const PRESET: String = "res://src/player/diver_motion_tuning.tres"

var tuning: DiverMotionTuning
var diver: LabDiver
var panel: SuitLabPanel
var helmet: DiveSuitView
var observer: DemoCamera
## When true the lab reads no keys; tests call [method LabDiver.tick] themselves.
var scripted: bool = false
var observing: bool = false


func _ready() -> void:
	tuning = (load(PRESET) as DiverMotionTuning).duplicate() as DiverMotionTuning
	_build_seabed()
	diver = LabDiver.new(tuning)
	add_child(diver)
	_build_helmet()
	observer = (load("res://src/lab/demo_camera.tscn") as PackedScene).instantiate() as DemoCamera
	observer.framing_size = 8.0
	observer.focus_point = Vector3(0.0, 0.5, -8.0)
	add_child(observer)
	observer.set_process(false)
	observer.set_process_unhandled_input(false)
	observer.legend.visible = false
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	panel = SuitLabPanel.new()
	layer.add_child(panel)
	panel.setup(tuning)
	panel.applied.connect(_on_applied)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, 30.0, 0.0)
	add_child(sun)
	diver.camera.make_current()


func _process(delta: float) -> void:
	if scripted or observing:
		return
	var move: Vector2 = Vector2(_axis(KEY_D, KEY_A), _axis(KEY_S, KEY_W))
	var turn: float = _axis(KEY_E, KEY_Q) + _axis(KEY_RIGHT, KEY_LEFT)
	diver.tick(delta, move, turn, Input.is_key_pressed(KEY_SPACE), Input.is_key_pressed(KEY_F))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		match (event as InputEventKey).keycode:
			KEY_O:
				toggle_observer()
			KEY_R:
				diver.reset()


## Swap the active camera between the diver's eyes and the demo camera.
func toggle_observer() -> void:
	observing = not observing
	observer.set_process(observing)
	observer.set_process_unhandled_input(observing)
	diver.body.visible = observing
	if observing:
		observer.camera.make_current()
	else:
		diver.camera.make_current()


func _axis(positive: Key, negative: Key) -> float:
	return float(Input.is_key_pressed(positive)) - float(Input.is_key_pressed(negative))


func _on_applied(_param: StringName, _value: float) -> void:
	diver.apply_tuning()
	diver.body.visible = observing


func _build_helmet() -> void:
	helmet = DiveSuitView.new()
	var quad: MeshInstance3D = MeshInstance3D.new()
	quad.name = "Quad"
	var mesh: QuadMesh = QuadMesh.new()
	mesh.size = Vector2(2.0, 2.0)
	quad.mesh = mesh
	quad.extra_cull_margin = 16384.0
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.render_priority = 12
	mat.shader = load("res://src/player/dive_suit_view.gdshader") as Shader
	quad.material_override = mat
	quad.visible = false
	helmet.add_child(quad)
	helmet.camera_path = NodePath("..")
	helmet.model_override = diver.suit
	diver.camera.add_child(helmet)


func _build_seabed() -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Palette.main().color(&"sub_black")
	var floor_mesh: MeshInstance3D = MeshInstance3D.new()
	var plane: BoxMesh = BoxMesh.new()
	plane.size = Vector3(30.0, 0.1, 40.0)
	plane.material = mat
	floor_mesh.mesh = plane
	floor_mesh.position = Vector3(0.0, -0.05, -10.0)
	add_child(floor_mesh)
	for b: Dictionary in LabDiver.SEABED:
		var kind: StringName = b["kind"] as StringName
		if kind == &"gap":
			continue
		var p: Vector3 = b["pos"] as Vector3
		var s: Vector3 = b["size"] as Vector3
		var box: MeshInstance3D = MeshInstance3D.new()
		var m: BoxMesh = BoxMesh.new()
		m.size = s if kind != &"ledge" else Vector3(s.x, p.y, s.z)
		m.material = mat
		box.mesh = m
		box.position = Vector3(p.x, m.size.y * 0.5, p.z)
		box.name = String(kind).capitalize()
		add_child(box)
