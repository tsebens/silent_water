class_name DemoCamera
extends Node3D
## Drop-in dev camera for asset demos. Translates input events to a `DemoCameraModel` and applies it to a Camera3D.
## WASD moves the focus, Q/E down/up, Shift faster, right-drag orbits, middle-drag pans, wheel zooms, F or Home
## resets, P toggles perspective and orthographic.

@export var framing_size: float = 2.0
@export var focus_point: Vector3 = Vector3.ZERO

var model: DemoCameraModel = DemoCameraModel.new()
var camera: Camera3D
var legend: CanvasLayer

var _orbiting: bool = false
var _panning: bool = false


func _ready() -> void:
	camera = $Camera3D as Camera3D
	legend = $Legend as CanvasLayer
	model.frame(framing_size, focus_point)
	_style_legend()
	_apply()


func _process(delta: float) -> void:
	var move: Vector3 = Vector3(
		_axis(KEY_D, KEY_A), _axis(KEY_E, KEY_Q), _axis(KEY_W, KEY_S))
	model.step(delta, move, Input.is_key_pressed(KEY_SHIFT))
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_RIGHT:
				_orbiting = mb.pressed
			MOUSE_BUTTON_MIDDLE:
				_panning = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				model.zoom(1.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				model.zoom(-1.0)
	elif event is InputEventMouseMotion:
		var rel: Vector2 = (event as InputEventMouseMotion).relative
		if _orbiting:
			model.orbit(rel)
		elif _panning:
			model.pan(rel)
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		match (event as InputEventKey).keycode:
			KEY_F, KEY_HOME:
				model.reset()
			KEY_P:
				model.toggle_projection()
	_apply()


func _axis(positive: Key, negative: Key) -> float:
	return float(Input.is_key_pressed(positive)) - float(Input.is_key_pressed(negative))


func _apply() -> void:
	if camera == null:
		return
	var viewport: Viewport = get_viewport()
	if viewport != null and viewport.get_visible_rect().size.y > 0.0:
		var size: Vector2 = viewport.get_visible_rect().size
		model.set_aspect(size.x / size.y)
	camera.global_transform = Transform3D(model.transform().basis, model.position())
	camera.fov = DemoCameraModel.FOV_DEG
	if model.orthographic:
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = model.ortho_size()
	else:
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.near = maxf(model.framing_size * 0.01, 0.01)
	camera.far = model.max_distance() * 4.0 + model.framing_size * 10.0


func _style_legend() -> void:
	var panel: PanelContainer = legend.get_node("Panel") as PanelContainer
	var label: Label = panel.get_node("Keys") as Label
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Palette.main().color(&"info_black")
	box.bg_color.a = 0.7
	box.set_content_margin_all(8.0)
	panel.add_theme_stylebox_override(&"panel", box)
	label.add_theme_color_override(&"font_color", Palette.main().color(&"light_work_white"))
