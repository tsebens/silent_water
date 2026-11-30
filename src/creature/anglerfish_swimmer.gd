class_name AnglerfishSwimmer
extends Node3D
## The generated anglerfish with a slow, heavy procedural swim: a travelling wave along spine and tail,
## a swaying lure, a breathing jaw with a `snap()` trigger, and sculling fins. One pose per frame, no physics.
## Bones are found by the names in `tuning`, never by index. Set `speed` (0 to 1) from outside.

@export var tuning: AnglerfishTuning = preload("res://src/creature/anglerfish_tuning.tres")

## 0 to 1: raises the wave frequency and amplitude. At 0 the fish hangs and sculls with its pectorals.
var speed: float = 0.0
## True once `setup()` found every bone.
var ready_ok: bool = false

var _skel: Skeleton3D = null
var _body: Array[int] = []        ## spine bones then tail
var _head: int = -1
var _jaw: int = -1
var _lure: Array[int] = []
var _pectoral: Array[int] = []
var _fins: Array[int] = []
var _rest: Dictionary = {}        ## bone index -> Quaternion
var _phase: float = 0.0
var _lure_phase: float = 0.0
var _gape_phase: float = 0.0
var _flap: float = 0.0
var _flutter: float = 0.0
var _snap_t: float = -1.0         ## seconds since the snap began; negative when idle


func _ready() -> void:
	var found: Array[Node] = find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("AnglerfishSwimmer: no Skeleton3D under %s" % name)
		return
	setup(found[0] as Skeleton3D)


## Find every bone by name. A missing bone is an error (push_error) and returns false.
func setup(skel: Skeleton3D) -> bool:
	ready_ok = false
	if tuning == null:
		tuning = AnglerfishTuning.new()
	_skel = skel
	_body.clear()
	_lure.clear()
	_pectoral.clear()
	_fins.clear()
	_rest.clear()
	var missing: PackedStringArray = PackedStringArray()
	for n: String in tuning.spine_bones:
		_body.append(_find(n, missing))
	_body.append(_find(String(tuning.tail_bone), missing))
	_head = _find(String(tuning.head_bone), missing)
	_jaw = _find(String(tuning.jaw_bone), missing)
	for n: String in tuning.lure_bones:
		_lure.append(_find(n, missing))
	for n: String in tuning.pectoral_bones:
		_pectoral.append(_find(n, missing))
	for n: String in tuning.fin_bones:
		_fins.append(_find(n, missing))
	if not missing.is_empty():
		push_error("AnglerfishSwimmer: skeleton has no bone named %s" % ", ".join(missing))
		return false
	var all: Array[int] = _body + _lure + _pectoral + _fins
	all.append(_head)
	all.append(_jaw)
	for i: int in all:
		_rest[i] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
	# Each instance starts at a random phase so two fish do not move in step.
	_phase = randf() * TAU
	_lure_phase = randf() * TAU
	_gape_phase = randf() * TAU
	_flap = randf() * TAU
	_flutter = randf() * TAU
	ready_ok = true
	return true


func _find(bone_name: String, missing: PackedStringArray) -> int:
	var i: int = _skel.find_bone(bone_name)
	if i < 0:
		missing.append(bone_name)
	return i


func set_speed(s: float) -> void:
	speed = clampf(s, 0.0, 1.0)


func get_phase() -> float:
	return _phase


func set_phase(p: float) -> void:
	_phase = p


## Start a snap: the jaw opens wide, then shuts fast.
func snap() -> void:
	_snap_t = 0.0


func is_snapping() -> bool:
	return _snap_t >= 0.0


func _process(delta: float) -> void:
	if not ready_ok:
		return
	advance(minf(delta, 0.1))
	pose()


## Advance every clock by `delta` seconds.
func advance(delta: float) -> void:
	_phase = fmod(_phase + TAU * body_frequency(tuning, speed) * delta, TAU)
	_lure_phase = fmod(_lure_phase + TAU * tuning.lure_frequency * delta, TAU)
	_gape_phase = fmod(_gape_phase + TAU * tuning.gape_frequency * delta, TAU)
	_flap = fmod(_flap + TAU * tuning.pectoral_frequency * delta, TAU)
	_flutter = fmod(_flutter + TAU * tuning.flutter_frequency * delta, TAU)
	if _snap_t >= 0.0:
		_snap_t += delta
		if _snap_t >= tuning.snap_open_time + tuning.snap_close_time:
			_snap_t = -1.0


## Write the pose for the current clocks to the skeleton.
func pose() -> void:
	if _skel == null or not ready_ok:
		return
	for k: int in _body.size():
		_drive(_body[k], body_yaw(tuning, k, _phase, speed), 0.0)
	_drive(_head, head_yaw(tuning, _phase, speed), 0.0)
	for k: int in _lure.size():
		_drive(_lure[k], lure_yaw(tuning, k, _lure_phase), lure_pitch(tuning, k, _lure_phase))
	var snap_t: float = _snap_t if _snap_t >= 0.0 else -1.0
	_drive(_jaw, 0.0, tuning.jaw_open_sign * jaw_angle(tuning, _gape_phase, snap_t))
	for k: int in _pectoral.size():
		_drive(_pectoral[k], pectoral_yaw(tuning, _flap, _flutter, speed) * (1.0 if k % 2 == 0 else -1.0), 0.0)
	for k: int in _fins.size():
		_drive(_fins[k], fin_yaw(tuning, _flutter + float(k) * 2.0), 0.0)


func _drive(bone: int, yaw: float, pitch: float) -> void:
	_skel.set_bone_pose_rotation(bone, (_rest[bone] as Quaternion) * Quaternion(Vector3.UP, yaw) * Quaternion(Vector3.RIGHT, pitch))


# ---- motion formulas (pure) -------------------------------------------------

## Body wave frequency (Hz) for a speed in 0..1.
static func body_frequency(t: AnglerfishTuning, speed: float) -> float:
	return lerpf(t.idle_frequency, t.swim_frequency, clampf(speed, 0.0, 1.0))


## Yaw (radians) of body chain bone `index` (spine bones, then tail): amplitude x sin(phase - lag x index).
static func body_yaw(t: AnglerfishTuning, index: int, phase: float, speed: float) -> float:
	var amp: float = deg_to_rad(t.body_yaw_deg[mini(index, t.body_yaw_deg.size() - 1)])
	amp *= lerpf(t.idle_amplitude, 1.0, clampf(speed, 0.0, 1.0))
	return amp * sin(phase - TAU * t.lag_per_bone * float(index))


## The heavy head moves a little, in antiphase with the front of the wave.
static func head_yaw(t: AnglerfishTuning, phase: float, speed: float) -> float:
	return -deg_to_rad(t.head_yaw_deg) * lerpf(t.idle_amplitude, 1.0, clampf(speed, 0.0, 1.0)) * sin(phase)


## Lure bone `index` yaw: its own slow cycle, lagging the body and the bone before it.
static func lure_yaw(t: AnglerfishTuning, index: int, lure_phase: float) -> float:
	var a: float = deg_to_rad(t.lure_swing_deg[mini(index, t.lure_swing_deg.size() - 1)])
	return a * sin(lure_phase - TAU * (t.lure_body_lag + t.lure_lag_per_bone * float(index)))


## Lure bone `index` pitch (the bob), on a different rate so the tip traces a loop.
static func lure_pitch(t: AnglerfishTuning, index: int, lure_phase: float) -> float:
	var a: float = deg_to_rad(t.lure_bob_deg[mini(index, t.lure_bob_deg.size() - 1)])
	return a * sin(lure_phase * t.lure_bob_ratio - TAU * (t.lure_body_lag + t.lure_lag_per_bone * float(index)))


## Snap envelope 0..1: smooth rise over `snap_open_time`, fast fall over `snap_close_time`. 0 when `snap_t` < 0 or past the end.
static func snap_envelope(t: AnglerfishTuning, snap_t: float) -> float:
	if snap_t < 0.0:
		return 0.0
	if snap_t < t.snap_open_time:
		return smoothstep(0.0, 1.0, snap_t / maxf(t.snap_open_time, 0.0001))
	var c: float = (snap_t - t.snap_open_time) / maxf(t.snap_close_time, 0.0001)
	return 1.0 - smoothstep(0.0, 1.0, c) if c < 1.0 else 0.0


## Jaw opening (radians): the breathing gape, raised toward `snap_open_deg` by the snap envelope.
static func jaw_angle(t: AnglerfishTuning, gape_phase: float, snap_t: float) -> float:
	var breath: float = deg_to_rad(lerpf(t.gape_min_deg, t.gape_max_deg, 0.5 + 0.5 * sin(gape_phase)))
	return lerpf(breath, deg_to_rad(t.snap_open_deg), snap_envelope(t, snap_t))


## Pectoral scull yaw (left fin; negate for the right): bigger when hanging at speed 0, plus flutter.
static func pectoral_yaw(t: AnglerfishTuning, flap_phase: float, flutter_phase: float, speed: float) -> float:
	var gain: float = 1.0 + t.pectoral_idle_gain * (1.0 - clampf(speed, 0.0, 1.0))
	return deg_to_rad(t.pectoral_deg) * gain * sin(flap_phase) + deg_to_rad(t.flutter_deg) * 0.5 * sin(flutter_phase)


## Slight flutter for the dorsal and ventral fins.
static func fin_yaw(t: AnglerfishTuning, flutter_phase: float) -> float:
	return deg_to_rad(t.flutter_deg) * sin(flutter_phase)
