extends Camera3D
## Look-dev fly camera. Runs when the scene runs (F6), not in the editor viewport.
##   Right mouse drag   look around
##   Middle mouse drag  pan
##   Mouse wheel        zoom (move toward / away from where you look)
##   Shift + wheel      change fly speed
##   W A S D            fly forward / left / back / right
##   Q / E              down / up
##   Shift              faster

@export var move_speed: float = 1.5          ## metres per second
@export var fast_multiplier: float = 4.0
@export var look_sensitivity: float = 0.25   ## degrees per pixel
@export var pan_speed: float = 0.002         ## metres per pixel, scaled by move_speed
@export var zoom_step: float = 0.15          ## metres per wheel notch, scaled by move_speed

var _yaw: float = 0.0
var _pitch: float = 0.0


func _ready() -> void:
	_yaw = rotation_degrees.y
	_pitch = rotation_degrees.x


func _unhandled_input(event: InputEvent) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if mb.pressed else Input.MOUSE_MODE_VISIBLE
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var notch: float = 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			if mb.shift_pressed:
				move_speed *= pow(1.2, notch)
			else:
				global_position -= global_basis.z * notch * zoom_step * move_speed
		return
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	if mm == null:
		return
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_yaw -= mm.relative.x * look_sensitivity
		_pitch = clampf(_pitch - mm.relative.y * look_sensitivity, -89.0, 89.0)
		rotation_degrees = Vector3(_pitch, _yaw, 0.0)
	elif Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		var k: float = pan_speed * move_speed
		global_position += (-global_basis.x * mm.relative.x + global_basis.y * mm.relative.y) * k


func _process(delta: float) -> void:
	var dir: Vector3 = Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		dir -= global_basis.z
	if Input.is_physical_key_pressed(KEY_S):
		dir += global_basis.z
	if Input.is_physical_key_pressed(KEY_A):
		dir -= global_basis.x
	if Input.is_physical_key_pressed(KEY_D):
		dir += global_basis.x
	if Input.is_physical_key_pressed(KEY_E):
		dir += Vector3.UP
	if Input.is_physical_key_pressed(KEY_Q):
		dir -= Vector3.UP
	if dir == Vector3.ZERO:
		return
	var speed: float = move_speed * (fast_multiplier if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
	global_position += dir.normalized() * speed * delta
