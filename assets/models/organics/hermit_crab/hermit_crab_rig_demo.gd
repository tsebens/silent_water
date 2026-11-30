class_name HermitCrabRigDemo
extends Node3D
## Review demo for the rigged hermit crab: it walks sideways a short way along X, stops, walks back, and loops. Keys: 1, 2, 3
## set the speed to slow, medium and fast; Space raises the claws. Camera keys come from DemoCamera.

## Speed (0..1) for each of the keys 1, 2, 3.
const SPEEDS: Dictionary = {KEY_1: 0.3, KEY_2: 0.6, KEY_3: 1.0}
## How far (m) the crab walks from its start before it turns round.
const PATH_LENGTH: float = 0.1
## Seconds it stands at each end of the path.
const PAUSE_SECONDS: float = 1.5

@onready var walker: CrabWalker = $HermitCrabWalker as CrabWalker

var _origin: Vector3 = Vector3.ZERO
var _along: float = 0.0       ## metres from the origin along +X
var _pause_left: float = 0.0
var _speed: float = SPEEDS[KEY_2]
var _walking: bool = true


func _ready() -> void:
	_origin = walker.position
	walker.set_direction(CrabModifier.RIGHT)
	walker.set_speed(_speed)


func _process(delta: float) -> void:
	step(delta)


## Advance the walk by `delta` seconds: move along the path, pause at an end, then turn and walk back.
func step(delta: float) -> void:
	if not _walking:
		_pause_left -= delta
		if _pause_left <= 0.0:
			_walking = true
			walker.set_speed(_speed)
		return
	var sign_x: float = float(walker.modifier.direction)
	_along += sign_x * ground_speed(walker.tuning, _speed) * delta
	var at_end: bool = _along >= PATH_LENGTH if sign_x > 0.0 else _along <= 0.0
	_along = clampf(_along, 0.0, PATH_LENGTH)
	walker.position = _origin + Vector3(_along, 0.0, 0.0)
	if at_end:
		_walking = false
		_pause_left = PAUSE_SECONDS
		walker.set_speed(0.0)
		walker.set_direction(-walker.modifier.direction)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if k.pressed and not k.echo:
			handle_key(k.keycode)


## Apply a key. Returns true when the key was one of ours.
func handle_key(keycode: Key) -> bool:
	if SPEEDS.has(keycode):
		_speed = speed_for_key(keycode)
		if _walking:
			walker.set_speed(_speed)
		return true
	if keycode == KEY_SPACE:
		walker.raise()
		return true
	return false


## Speed for key 1, 2 or 3; -1 for any other key.
static func speed_for_key(keycode: Key) -> float:
	return float(SPEEDS[keycode]) if SPEEDS.has(keycode) else -1.0


## Metres per second the body travels at `speed`: one stride per walk cycle.
static func ground_speed(t: CrabTuning, speed: float) -> float:
	return t.stride * lerpf(t.stride_slow_share, 1.0, speed) * CrabModifier.walk_frequency(t, speed)
