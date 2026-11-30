class_name LanternfishRigDemo
extends Node3D
## Review demo for the rigged lanternfish: it cruises above the floor grid, swimming in place.
## Keys: 1, 2, 3 set speed to idle, cruise and fast. Camera keys come from DemoCamera.

## Speed (0..1) for each of the keys 1, 2, 3.
const SPEEDS: Dictionary = {KEY_1: 0.0, KEY_2: 0.5, KEY_3: 1.0}
const HOVER_HEIGHT: float = 0.1

@onready var swimmer: LanternfishSwimmer = $LanternfishSwimmer as LanternfishSwimmer


func _ready() -> void:
	swimmer.position = Vector3(0.0, HOVER_HEIGHT, 0.0)
	swimmer.set_speed(speed_for_key(KEY_2))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if k.pressed and not k.echo:
			handle_key(k.keycode)


## Apply a key. Returns true when the key was one of ours.
func handle_key(keycode: Key) -> bool:
	if SPEEDS.has(keycode):
		swimmer.set_speed(speed_for_key(keycode))
		return true
	return false


## Speed for key 1, 2 or 3; -1 for any other key.
static func speed_for_key(keycode: Key) -> float:
	return float(SPEEDS[keycode]) if SPEEDS.has(keycode) else -1.0
