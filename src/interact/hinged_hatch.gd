class_name HingedHatch
extends Hatch
## A [Hatch] whose leaf swings about its local Y axis between shut (0 degrees) and
## [member open_angle_deg]. The leaf eases toward the angle for the current value, so a
## replicated jump still looks like a swing. Open state, latch, lamps, clank and [method gate]
## (the ladder hand-off) all come from [Hatch].

## The swinging leaf. Unset: nothing is posed.
@export var leaf: Node3D
## Swing of the leaf when fully open (degrees, at least [constant MIN_OPEN_DEG]).
@export var open_angle_deg: float = 100.0
## 1 swings the leaf toward +Y rotation when opening, -1 the other way (the hinge side).
@export_enum("Right:1", "Left:-1") var hinge_side: int = 1
## An on/off lever at the hatch: thrown to its on end it opens the hatch, back it closes it.
@export var lever: SwitchLever
## Easing rate toward the target angle (higher is quicker).
@export var ease_rate: float = 4.0

const MIN_OPEN_DEG: float = 95.0

var _target_deg: float = 0.0
var _angle_deg: float = 0.0
var _posed: bool = false


func _ready() -> void:
	super._ready()
	if lever != null:
		lever.value_changed.connect(_on_hatch_lever_changed)
		_sync_hatch_lever()


## Leaf angle (degrees) for a value: 0 shut, signed [member open_angle_deg] open.
func angle_for(v: float) -> float:
	var sign_f: float = float(signi(hinge_side if hinge_side != 0 else 1))
	return sign_f * maxf(open_angle_deg, MIN_OPEN_DEG) * inverse_lerp(min_value, max_value, v)


## The angle the leaf is at now (degrees), easing toward the target.
func current_angle_deg() -> float:
	return _angle_deg


func _apply_visual(v: float) -> void:
	_target_deg = angle_for(v)
	if not _posed:
		_angle_deg = _target_deg
		_posed = true
	_pose()
	if lever != null:
		_sync_hatch_lever()


func _process(delta: float) -> void:
	if is_equal_approx(_angle_deg, _target_deg):
		return
	_angle_deg = lerpf(_angle_deg, _target_deg, 1.0 - exp(-ease_rate * delta))
	if absf(_angle_deg - _target_deg) < 0.01:
		_angle_deg = _target_deg
	_pose()


func _pose() -> void:
	if leaf != null:
		leaf.rotation_degrees.y = _angle_deg


## The lever sits at its on end while the hatch is not shut.
func _sync_hatch_lever() -> void:
	if lever == null or lever.is_held_locally():
		return
	var want: float = lever.min_value if is_closed() else lever.max_value
	if is_equal_approx(lever.get_value(), want):
		return
	lever.state.set_value_silent(want)
	lever._apply_visual(want)


## Lever thrown by the local player: open or close through the base's move path
## ([method drive_to], which a latched hatch refuses).
func _on_hatch_lever_changed(value: float) -> void:
	if lever == null or not lever.is_held_locally():
		return
	var on: bool = value >= (lever.min_value + lever.max_value) * 0.5
	begin_interaction()
	drive_to(max_value if on else min_value)
	end_interaction()
	if latched:
		lever.drive_to(lever.min_value, true)
