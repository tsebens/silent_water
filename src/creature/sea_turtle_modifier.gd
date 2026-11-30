class_name SeaTurtleModifier
extends SkeletonModifier3D
## Swims a sea turtle: the front flippers stroke like wings in unison, the rear flippers steer, and the shell
## rises and falls with each stroke. One pose update per frame, no physics.
## Add as a child of the Skeleton3D, or call `SeaTurtleModifier.attach(turtle_root, tuning)`.
## Bones are found by the names in `tuning`, never by index. Front flippers run along X (stroke = roll about Z),
## the rear flippers along Z (sway = pitch about X).

@export var tuning: SeaTurtleTuning
## 0 to 1: raises stroke frequency and amplitude.
var speed: float = 0.0
## -1 to 1: positive turns toward +X (the left): the right front flipper strokes harder, the left rear flipper drags.
var turn: float = 0.0
## True once `setup()` found every bone.
var ready_ok: bool = false

var _phase: float = 0.0
var _left: Array[int] = []
var _right: Array[int] = []
var _shell: int = -1
var _rear_l: int = -1
var _rear_r: int = -1
var _rest: Dictionary = {}        ## bone index -> Quaternion
var _shell_pos: Vector3 = Vector3.ZERO
var _last_usec: int = 0


## Make a modifier on the first Skeleton3D under `root`. Returns null (with push_error) on failure.
static func attach(root: Node, swim_tuning: SeaTurtleTuning = null) -> SeaTurtleModifier:
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("SeaTurtleModifier: no Skeleton3D under %s" % root.name)
		return null
	var skel: Skeleton3D = found[0] as Skeleton3D
	var m: SeaTurtleModifier = SeaTurtleModifier.new()
	m.tuning = swim_tuning if swim_tuning != null else SeaTurtleTuning.new()
	skel.add_child(m)
	if not m.setup(skel):
		skel.remove_child(m)
		m.free()
		return null
	return m


func _ready() -> void:
	if not ready_ok:
		var skel: Skeleton3D = get_parent() as Skeleton3D
		if skel != null:
			setup(skel)


## Find every bone by name. A missing bone is an error (push_error) and returns false.
func setup(skel: Skeleton3D) -> bool:
	ready_ok = false
	if tuning == null:
		tuning = SeaTurtleTuning.new()
	_left.clear()
	_right.clear()
	_rest.clear()
	var missing: PackedStringArray = PackedStringArray()
	for n: String in tuning.left_front_bones:
		_left.append(_find(skel, n, missing))
	for n: String in tuning.right_front_bones:
		_right.append(_find(skel, n, missing))
	_shell = _find(skel, String(tuning.shell_bone), missing)
	_rear_l = _find(skel, String(tuning.left_rear_bone), missing)
	_rear_r = _find(skel, String(tuning.right_rear_bone), missing)
	if not missing.is_empty():
		push_error("SeaTurtleModifier: skeleton has no bone named %s" % ", ".join(missing))
		_left.clear()
		_right.clear()
		return false
	for i: int in _left + _right + [_rear_l, _rear_r]:
		_rest[i] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
	_shell_pos = skel.get_bone_rest(_shell).origin
	# Each instance starts at a random phase so two turtles do not stroke in step.
	_phase = randf() * TAU
	ready_ok = true
	return true


func _find(skel: Skeleton3D, bone_name: String, missing: PackedStringArray) -> int:
	var i: int = skel.find_bone(bone_name)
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


## Advance the stroke clock by `delta` seconds.
func advance(delta: float) -> void:
	_phase = fmod(_phase + TAU * frequency(tuning, speed) * delta, TAU)


## Write the pose for the current phase to the skeleton.
func pose() -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null or not ready_ok:
		return
	for k: int in _left.size():
		_drive(skel, _left[k], Vector3.BACK, front_stroke(tuning, k, _phase, speed, turn, 1.0))
	for k: int in _right.size():
		_drive(skel, _right[k], Vector3.BACK, front_stroke(tuning, k, _phase, speed, turn, -1.0))
	_drive(skel, _rear_l, Vector3.RIGHT, rear_angle(tuning, _phase, speed, turn, 1.0))
	_drive(skel, _rear_r, Vector3.RIGHT, rear_angle(tuning, _phase, speed, turn, -1.0))
	skel.set_bone_pose_position(_shell, _shell_pos + Vector3.UP * bob(tuning, _phase, speed))


func _drive(skel: Skeleton3D, bone: int, axis: Vector3, angle: float) -> void:
	skel.set_bone_pose_rotation(bone, (_rest[bone] as Quaternion) * Quaternion(axis, angle))


func _process_modification() -> void:
	var now: int = Time.get_ticks_usec()
	var delta: float = 0.0 if _last_usec == 0 else minf(float(now - _last_usec) / 1.0e6, 0.1)
	_last_usec = now
	advance(delta)
	pose()


# ---- motion formulas (pure) -------------------------------------------------

## Stroke frequency (Hz) for a speed in 0..1.
static func frequency(t: SeaTurtleTuning, speed: float) -> float:
	return lerpf(t.idle_frequency, t.swim_frequency, clampf(speed, 0.0, 1.0))


static func _gain(t: SeaTurtleTuning, speed: float) -> float:
	return lerpf(t.idle_amplitude, 1.0, clampf(speed, 0.0, 1.0))


## Stroke (radians, about the flipper's own axis) of front bone `index`, root to tip. `side` is +1 for the left
## flipper, -1 for the right: both stroke together (the right is the mirror). A turn strengthens the outer flipper
## and weakens the inner one.
static func front_stroke(t: SeaTurtleTuning, index: int, phase: float, speed: float, turn: float, side: float) -> float:
	var deg: float = t.front_stroke_deg[mini(index, t.front_stroke_deg.size() - 1)] if not t.front_stroke_deg.is_empty() else 0.0
	# Turning toward +X (left): the right flipper (side -1) is the outer one.
	var bias: float = 1.0 - side * clampf(turn, -1.0, 1.0) * t.turn_front_bias
	return side * deg_to_rad(deg) * _gain(t, speed) * bias * sin(phase - TAU * t.front_lag_per_bone * float(index))


## Rear flipper pitch (radians): a gentle counter-beat, plus the steering drag on the inside of the turn.
static func rear_angle(t: SeaTurtleTuning, phase: float, speed: float, turn: float, side: float) -> float:
	var sway: float = deg_to_rad(t.rear_sway_deg) * _gain(t, speed) * sin(phase + PI)
	var drag: float = deg_to_rad(t.turn_rear_deg) * maxf(0.0, side * clampf(turn, -1.0, 1.0))
	return sway + drag


## Height (metres) of the shell above rest: rises through the stroke, a quarter cycle behind it.
static func bob(t: SeaTurtleTuning, phase: float, speed: float) -> float:
	return t.bob_height * _gain(t, speed) * sin(phase - TAU * t.bob_lag)
