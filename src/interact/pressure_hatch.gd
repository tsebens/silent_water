class_name PressureHatch
extends HingedHatch
## A [HingedHatch] worked by a hand wheel. Turning [member wheel] off its closed end unlatches
## the hatch and opens it through the base's move path ([method drive_to]); turning it back to
## the closed end shuts it. It never refuses to open for depth: this is the way out to the sea,
## and flooding is the sub's rule. The leaf swing, lamps, clank, [method is_open], [method gate]
## and replication all come from [HingedHatch] and [Hatch].

## The hand wheel. Its closed end is its min value. Optional.
@export var wheel: Valve


func _ready() -> void:
	super._ready()
	if wheel != null:
		wheel.value_changed.connect(_on_wheel_changed)
		_sync_wheel()


func _apply_visual(v: float) -> void:
	super._apply_visual(v)
	if wheel != null:
		_sync_wheel()


## The wheel follows the hatch when the hatch is moved another way (ladder, replication).
func _sync_wheel() -> void:
	if wheel == null or wheel.is_held_locally():
		return
	var want: float = lerpf(wheel.min_value, wheel.max_value, inverse_lerp(min_value, max_value, state.value))
	if is_equal_approx(wheel.get_value(), want):
		return
	wheel.state.set_value_silent(want)
	wheel._apply_visual(want)


## Wheel turned by the local player: off the closed end it unlatches and the hatch follows
## the wheel; back at the closed end the hatch shuts. The host decides, as for any move.
func _on_wheel_changed(value: float) -> void:
	if wheel == null or not wheel.is_held_locally():
		return
	var t: float = inverse_lerp(wheel.min_value, wheel.max_value, value)
	var target: float = lerpf(min_value, max_value, t)
	if latched and t > 0.0:
		request_latch(false)
	begin_interaction()
	drive_to(target)
	end_interaction()
	if latched:
		wheel.drive_to(wheel.min_value, true)
