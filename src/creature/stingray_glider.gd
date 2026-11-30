class_name StingrayGlider
extends Node3D
## The generated stingray with a slow procedural glide: a wave runs outward along each wing and on down the
## spine, and the tail trails behind it. One pose per frame, no physics.
## Bones are found by the names in `tuning`, never by index. Set `speed` and `turn` from outside.
## The rig's bones all rest axis-aligned with the model: wings run along X (flap = roll about Z),
## spine and tail run along Z (pitch about X, sway about Y).

@export var tuning: StingrayGlideTuning = preload("res://src/creature/stingray_glide_tuning.tres")

## 0 to 1: raises the wave frequency and amplitude.
var speed: float = 0.0
## -1 to 1: banks the wings and bends the tail; positive lowers the left (+X) wing.
var turn: float = 0.0
## True once `setup()` found every bone.
var ready_ok: bool = false

var _skel: Skeleton3D = null
var _left: Array[int] = []
var _right: Array[int] = []
var _spine: Array[int] = []
var _tail: Array[int] = []
var _rest: Dictionary = {}        ## bone index -> Quaternion
var _phase: float = 0.0


func _ready() -> void:
	var found: Array[Node] = find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("StingrayGlider: no Skeleton3D under %s" % name)
		return
	setup(found[0] as Skeleton3D)


## Find every bone by name. A missing bone is an error (push_error) and returns false.
func setup(skel: Skeleton3D) -> bool:
	ready_ok = false
	if tuning == null:
		tuning = StingrayGlideTuning.new()
	_skel = skel
	_left.clear()
	_right.clear()
	_spine.clear()
	_tail.clear()
	_rest.clear()
	var missing: PackedStringArray = PackedStringArray()
	for n: String in tuning.left_wing_bones:
		_left.append(_find(n, missing))
	for n: String in tuning.right_wing_bones:
		_right.append(_find(n, missing))
	for n: String in tuning.spine_bones:
		_spine.append(_find(n, missing))
	for n: String in tuning.tail_bones:
		_tail.append(_find(n, missing))
	if not missing.is_empty():
		push_error("StingrayGlider: skeleton has no bone named %s" % ", ".join(missing))
		return false
	for i: int in _left + _right + _spine + _tail:
		_rest[i] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
	# Each instance starts at a random phase so two rays do not glide in step.
	_phase = randf() * TAU
	ready_ok = true
	return true


func _find(bone_name: String, missing: PackedStringArray) -> int:
	var i: int = _skel.find_bone(bone_name)
	if i < 0:
		missing.append(bone_name)
	return i


func set_speed(s: float) -> void:
	speed = clampf(s, 0.0, 1.0)


func set_turn(t: float) -> void:
	turn = clampf(t, -1.0, 1.0)


func get_phase() -> float:
	return _phase


func set_phase(p: float) -> void:
	_phase = p


func _process(delta: float) -> void:
	if not ready_ok:
		return
	advance(minf(delta, 0.1))
	pose()


## Advance the wave clock by `delta` seconds.
func advance(delta: float) -> void:
	_phase = fmod(_phase + TAU * frequency(tuning, speed) * delta, TAU)


## Write the pose for the current phase to the skeleton.
func pose() -> void:
	if _skel == null or not ready_ok:
		return
	for k: int in _left.size():
		_drive(_left[k], Vector3.BACK, wing_flap(tuning, k, _phase, speed, turn, 1.0))
	for k: int in _right.size():
		_drive(_right[k], Vector3.BACK, wing_flap(tuning, k, _phase, speed, turn, -1.0))
	for k: int in _spine.size():
		_drive(_spine[k], Vector3.RIGHT, spine_pitch(tuning, k, _phase, speed))
	for k: int in _tail.size():
		_drive(_tail[k], Vector3.UP, tail_sway(tuning, k, _phase, speed, turn))


func _drive(bone: int, axis: Vector3, angle: float) -> void:
	_skel.set_bone_pose_rotation(bone, (_rest[bone] as Quaternion) * Quaternion(axis, angle))


# ---- motion formulas (pure) -------------------------------------------------

## Wave frequency (Hz) for a speed in 0..1.
static func frequency(t: StingrayGlideTuning, speed: float) -> float:
	return lerpf(t.idle_frequency, t.swim_frequency, clampf(speed, 0.0, 1.0))


static func _gain(t: StingrayGlideTuning, speed: float) -> float:
	return lerpf(t.idle_amplitude, 1.0, clampf(speed, 0.0, 1.0))


static func _at(values: PackedFloat32Array, index: int) -> float:
	return values[mini(index, values.size() - 1)] if not values.is_empty() else 0.0


## Flap (radians, about the wing's own axis) of wing bone `index`, root to tip. `side` is +1 for the left wing, -1
## for the right: both wings flap together (the right is the mirror), and a turn banks them oppositely.
static func wing_flap(t: StingrayGlideTuning, index: int, phase: float, speed: float, turn: float, side: float) -> float:
	var wave: float = deg_to_rad(_at(t.wing_flap_deg, index)) * _gain(t, speed) \
		* sin(phase - TAU * t.wing_lag_per_bone * float(index))
	var pos: float = float(index + 1) / float(maxi(t.wing_flap_deg.size(), 1))
	var bank: float = -deg_to_rad(t.turn_bank_deg) * clampf(turn, -1.0, 1.0) * pos
	return side * (wave + bank)


## Pitch (radians) of spine bone `index`, nose to rear: the wave carries on down the body, a step behind the wing.
static func spine_pitch(t: StingrayGlideTuning, index: int, phase: float, speed: float) -> float:
	var n: int = maxi(t.spine_bones.size() - 1, 1)
	var amp: float = deg_to_rad(t.spine_flex_deg) * float(index) / float(n) * _gain(t, speed)
	return amp * sin(phase - TAU * t.spine_lag_per_bone * float(index))


## Sway (radians, about up) of tail bone `index`: trails the last spine bone, each bone a little later than the one
## before, plus the turn bend spread along the tail.
static func tail_sway(t: StingrayGlideTuning, index: int, phase: float, speed: float, turn: float) -> float:
	var lag: float = t.spine_lag_per_bone * float(t.spine_bones.size()) + t.tail_body_lag + t.tail_lag_per_bone * float(index)
	var wave: float = deg_to_rad(_at(t.tail_sway_deg, index)) * _gain(t, speed) * sin(phase - TAU * lag)
	var bend: float = deg_to_rad(t.turn_tail_deg) * clampf(turn, -1.0, 1.0) / float(maxi(t.tail_bones.size(), 1))
	return wave + bend
