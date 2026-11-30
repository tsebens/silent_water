class_name SeaCucumberRigDemo
extends Node3D
## Review demo for the rigged sea cucumber: it lies on the floor grid rippling and creeping a short way, then back.
## Keys: 1, 2, 3 set the intensity to low, medium and full. Camera keys come from DemoCamera.

## Intensity (0..1) for each of the keys 1, 2, 3.
const INTENSITIES: Dictionary = {KEY_1: 0.25, KEY_2: 0.6, KEY_3: 1.0}
## How far (m) the cucumber creeps from where it started before it turns round.
const CREEP_DISTANCE: float = 0.06

@onready var creeper: SeaCucumberCreeper = $SeaCucumberCreeper as SeaCucumberCreeper

var _origin: Vector3 = Vector3.ZERO
var _outward: Vector3 = Vector3.BACK
var _returning: bool = false


func _ready() -> void:
	_origin = creeper.position
	creeper.set_intensity(intensity_for_key(KEY_2))
	if creeper.ready_ok:
		_outward = creeper.transform.basis.orthonormalized() * creeper.heading()


func _process(_delta: float) -> void:
	_turn_if_due()


## Flip round at the far end of the creep and again when home.
func _turn_if_due() -> void:
	var along: float = (creeper.position - _origin).dot(_outward)
	if not _returning and along >= CREEP_DISTANCE:
		_returning = true
		creeper.rotate_y(PI)
	elif _returning and along <= 0.0:
		_returning = false
		creeper.rotate_y(PI)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if k.pressed and not k.echo:
			handle_key(k.keycode)


## Apply a key. Returns true when the key was one of ours.
func handle_key(keycode: Key) -> bool:
	if INTENSITIES.has(keycode):
		creeper.set_intensity(intensity_for_key(keycode))
		return true
	return false


## Intensity for key 1, 2 or 3; -1 for any other key.
static func intensity_for_key(keycode: Key) -> float:
	return float(INTENSITIES[keycode]) if INTENSITIES.has(keycode) else -1.0
