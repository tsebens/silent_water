class_name SquidJet
extends SkeletonModifier3D
## Jets a squid: the mantle pulses (narrows and surges), the fins ripple, the arms and tentacles stream together
## behind. One pose update per frame, no physics. Bones are found by the names in `tuning`, never by index.
## The rhythm (a quick squeeze, a slow refill) is `PulseModifier.contraction`.
## Add as a child of the Skeleton3D, or call `SquidJet.attach(squid_root, tuning)`.

@export var tuning: SquidJetTuning
## 0 to 1: raises jet rate and strength.
var speed: float = 0.0
## -1 to 1: positive turns toward +X (the left).
var turn: float = 0.0
## True once `setup()` found every bone.
var ready_ok: bool = false

var _phase: float = 0.0
var _mantle: int = -1
var _head: int = -1
var _fin_l: int = -1
var _fin_r: int = -1
var _trail: Array[int] = []
var _trail_depth: Array[int] = []
var _rest: Dictionary = {}        ## bone index -> Quaternion
var _mantle_pos: Vector3 = Vector3.ZERO
var _rhythm: PulseTuning = PulseTuning.new()
var _last_usec: int = 0


## Make a modifier on the first Skeleton3D under `root`. Returns null (with push_error) on failure.
static func attach(root: Node, jet_tuning: SquidJetTuning = null) -> SquidJet:
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("SquidJet: no Skeleton3D under %s" % root.name)
		return null
	var skel: Skeleton3D = found[0] as Skeleton3D
	var m: SquidJet = SquidJet.new()
	m.tuning = jet_tuning if jet_tuning != null else SquidJetTuning.new()
	skel.add_child(m)
	if not m.ready_ok:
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
		tuning = SquidJetTuning.new()
	_trail.clear()
	_trail_depth.clear()
	_rest.clear()
	var missing: PackedStringArray = PackedStringArray()
	_mantle = _find(skel, String(tuning.mantle_bone), missing)
	_head = _find(skel, String(tuning.head_bone), missing)
	_fin_l = _find(skel, String(tuning.left_fin_bone), missing)
	_fin_r = _find(skel, String(tuning.right_fin_bone), missing)
	var chain: int = 0
	var k: int = 0
	var left: int = 0
	for n: String in tuning.trail_bones:
		if left == 0:
			left = tuning.trail_chain_lengths[chain] if chain < tuning.trail_chain_lengths.size() else 1
			chain += 1
			k = 0
		_trail.append(_find(skel, n, missing))
		_trail_depth.append(k)
		k += 1
		left -= 1
	if not missing.is_empty():
		push_error("SquidJet: skeleton has no bone named %s" % ", ".join(missing))
		_trail.clear()
		_trail_depth.clear()
		return false
	for i: int in _trail + [_head, _fin_l, _fin_r]:
		_rest[i] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
	_mantle_pos = skel.get_bone_rest(_mantle).origin
	_rhythm.squeeze_share = tuning.squeeze_share
	# Each instance starts at a random phase so two squid do not jet in step.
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
	_phase = fposmod(p, TAU)


## Advance the jet clock by `delta` seconds.
func advance(delta: float) -> void:
	_phase = fmod(_phase + TAU * frequency(tuning, speed) * delta, TAU)


## Write the pose for the current phase to the skeleton.
func pose() -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null or not ready_ok:
		return
	var sq: float = mantle_scale(tuning, _phase, speed)
	skel.set_bone_pose_scale(_mantle, Vector3(sq, sq, 1.0))
	skel.set_bone_pose_scale(_head, Vector3(1.0 / sq, 1.0 / sq, 1.0))   # the head keeps its size
	skel.set_bone_pose_position(_mantle, _mantle_pos + Vector3.BACK * surge(tuning, _phase, speed))
	skel.set_bone_pose_rotation(_head, Quaternion(Vector3.UP, head_yaw(tuning, turn)) * (_rest[_head] as Quaternion))
	skel.set_bone_pose_rotation(_fin_l, Quaternion(Vector3.BACK, fin_angle(tuning, _phase, speed, turn, 1.0)) * (_rest[_fin_l] as Quaternion))
	skel.set_bone_pose_rotation(_fin_r, Quaternion(Vector3.BACK, fin_angle(tuning, _phase, speed, turn, -1.0)) * (_rest[_fin_r] as Quaternion))
	for k: int in _trail.size():
		var a: float = trail_angle(tuning, _trail_depth[k], _phase, speed)
		skel.set_bone_pose_rotation(_trail[k], Quaternion(Vector3.RIGHT, a) * (_rest[_trail[k]] as Quaternion))


func _process_modification() -> void:
	var now: int = Time.get_ticks_usec()
	var delta: float = 0.0 if _last_usec == 0 else minf(float(now - _last_usec) / 1.0e6, 0.1)
	_last_usec = now
	advance(delta)
	pose()


# ---- motion formulas (pure) -------------------------------------------------

## 0 to 1 squeeze at a phase (the shared pulse rhythm).
static func contraction(t: SquidJetTuning, phase: float) -> float:
	var r: PulseTuning = PulseTuning.new()
	r.squeeze_share = t.squeeze_share
	return PulseModifier.contraction(r, phase)


## Jets per second for a speed in 0..1.
static func frequency(t: SquidJetTuning, speed_: float) -> float:
	return lerpf(t.idle_frequency, t.jet_frequency, clampf(speed_, 0.0, 1.0))


static func _gain(t: SquidJetTuning, speed_: float) -> float:
	return lerpf(t.idle_amplitude, 1.0, clampf(speed_, 0.0, 1.0))


## Sideways scale of the mantle: narrows with the squeeze.
static func mantle_scale(t: SquidJetTuning, phase: float, speed_: float) -> float:
	return 1.0 - t.mantle_squeeze * _gain(t, speed_) * contraction(t, phase)


## Forward surge (metres) of the body at a phase.
static func surge(t: SquidJetTuning, phase: float, speed_: float) -> float:
	return t.surge * _gain(t, speed_) * contraction(t, phase)


## Head yaw (radians) for a turn.
static func head_yaw(t: SquidJetTuning, turn_: float) -> float:
	return deg_to_rad(t.turn_head_deg) * clampf(turn_, -1.0, 1.0)


## Fin ripple (radians about the fin's length). `side` is +1 for the left fin, -1 for the right: they ripple
## together, mirrored. The outer fin of a turn ripples harder.
static func fin_angle(t: SquidJetTuning, phase: float, speed_: float, turn_: float, side: float) -> float:
	var bias: float = 1.0 - side * clampf(turn_, -1.0, 1.0) * t.turn_fin_bias
	return side * deg_to_rad(t.fin_deg) * _gain(t, speed_) * bias * sin(phase * t.fin_waves)


## Streaming bend (radians about X) of the trailing bone `depth` along its chain: it lags the jet and bends more
## toward the tip. Every arm and tentacle gets the same angle so they stream together.
static func trail_angle(t: SquidJetTuning, depth: int, phase: float, speed_: float) -> float:
	var reach: float = float(depth + 1) / 3.0
	return deg_to_rad(t.trail_deg) * _gain(t, speed_) * reach * contraction(t, phase - TAU * t.trail_lag * float(depth + 1))
