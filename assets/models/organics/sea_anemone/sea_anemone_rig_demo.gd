class_name SeaAnemoneRigDemo
extends Node3D
## Review demo for the rigged sea anemone: it sways on the floor grid while the current direction turns slowly.
## Keys: 1, 2, 3 set the current to weak, medium and strong; Space withdraws the crown. Camera keys come from DemoCamera.

## Current strength (0..1) for each of the keys 1, 2, 3.
const STRENGTHS: Dictionary = {KEY_1: 0.25, KEY_2: 0.6, KEY_3: 1.0}
## Seconds for the current direction to turn once round.
const TURN_SECONDS: float = 30.0

@onready var swayer: SeaAnemoneSwayer = $SeaAnemoneSwayer as SeaAnemoneSwayer

var strength: float = 0.6
var _angle: float = 0.0


func _ready() -> void:
	_apply_current()


func _process(delta: float) -> void:
	_angle = fmod(_angle + TAU * delta / TURN_SECONDS, TAU)
	_apply_current()


func _apply_current() -> void:
	swayer.set_current(Vector3(cos(_angle), 0.0, sin(_angle)), strength)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if k.pressed and not k.echo:
			handle_key(k.keycode)


## Apply a key. Returns true when the key was one of ours.
func handle_key(keycode: Key) -> bool:
	if STRENGTHS.has(keycode):
		strength = strength_for_key(keycode)
		_apply_current()
		return true
	if keycode == KEY_SPACE:
		swayer.withdraw()
		return true
	return false


## Current strength for key 1, 2 or 3; -1 for any other key.
static func strength_for_key(keycode: Key) -> float:
	return float(STRENGTHS[keycode]) if STRENGTHS.has(keycode) else -1.0
