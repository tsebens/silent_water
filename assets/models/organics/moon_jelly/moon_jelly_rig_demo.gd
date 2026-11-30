class_name MoonJellyRigDemo
extends Node3D
## Review demo for the rigged moon jelly: it hovers above the floor grid, pulsing in place.
## Keys: 1, 2, 3 set the pulse intensity (slow, steady, hard). Camera keys come from DemoCamera.

## Intensity (0..1) for each of the keys 1, 2, 3.
const INTENSITIES: Dictionary = {KEY_1: 0.0, KEY_2: 0.5, KEY_3: 1.0}
const HOVER_HEIGHT: float = 0.25

## The pulse tuning for the jelly in `jelly_path`; other jellies reuse this demo by setting both on their scene.
@export var tuning: PulseTuning = preload("res://src/creature/moon_jelly_pulse_tuning.tres")
@export var jelly_path: NodePath = ^"MoonJelly"

@onready var jelly: Node3D = get_node(jelly_path) as Node3D
var pulse: PulseModifier = null


func _ready() -> void:
	jelly.position = Vector3(0.0, HOVER_HEIGHT, 0.0)
	pulse = PulseModifier.attach(jelly, tuning)
	if pulse != null:
		pulse.set_intensity(intensity_for_key(KEY_2))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if k.pressed and not k.echo:
			handle_key(k.keycode)


## Apply a key. Returns true when the key was one of ours.
func handle_key(keycode: Key) -> bool:
	if INTENSITIES.has(keycode):
		pulse.set_intensity(intensity_for_key(keycode))
		return true
	return false


## Intensity for key 1, 2 or 3; -1 for any other key.
static func intensity_for_key(keycode: Key) -> float:
	return float(INTENSITIES[keycode]) if INTENSITIES.has(keycode) else -1.0
