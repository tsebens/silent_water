@tool
class_name PulseModifier
extends SkeletonModifier3D
## Pulses a jellyfish: the rim contracts and relaxes, the body bobs up on each pulse and sinks between, and the arm
## and tentacle chains trail and lag. One pose update per frame, no physics. Bones come from the names in `tuning`.
## Add as a child of the Skeleton3D, or call `PulseModifier.attach(jelly_root, tuning)`.

@export var tuning: PulseTuning
## 0 to 1: raises the pulse rate and its amplitude.
var intensity: float = 0.5
## True once `setup()` found every bone.
var ready_ok: bool = false

var _phase: float = 0.0
var _root: int = -1
var _root_rest: Vector3 = Vector3.ZERO
var _rim: Array[int] = []
var _trail: Array[int] = []
var _trail_depth: Array[int] = []      ## position along its chain, 0 at the root
var _axis: Dictionary = {}             ## bone index -> axis (parent space) a positive angle swings the tip inward
var _rest: Dictionary = {}             ## bone index -> Quaternion
var _last_usec: int = 0


## Make a modifier on the first Skeleton3D under `root`. Returns null (with push_error) on failure.
static func attach(root: Node, pulse_tuning: PulseTuning = null) -> PulseModifier:
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("PulseModifier: no Skeleton3D under %s" % root.name)
		return null
	var skel: Skeleton3D = found[0] as Skeleton3D
	var m: PulseModifier = PulseModifier.new()
	m.tuning = pulse_tuning if pulse_tuning != null else PulseTuning.new()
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
		tuning = PulseTuning.new()
	_rim.clear()
	_trail.clear()
	_trail_depth.clear()
	_axis.clear()
	_rest.clear()
	var missing: PackedStringArray = PackedStringArray()
	_root = skel.find_bone(String(tuning.root_bone))
	if _root < 0:
		missing.append(String(tuning.root_bone))
	for n: String in tuning.rim_bones:
		var i: int = skel.find_bone(n)
		if i < 0:
			missing.append(n)
		_rim.append(i)
	var k: int = 0
	for n: String in tuning.trail_bones:
		var i: int = skel.find_bone(n)
		if i < 0:
			missing.append(n)
		_trail.append(i)
		_trail_depth.append(k % maxi(tuning.trail_chain_length, 1))
		k += 1
	if not missing.is_empty():
		push_error("PulseModifier: skeleton has no bone named %s" % ", ".join(missing))
		_rim.clear()
		_trail.clear()
		_trail_depth.clear()
		return false
	_root_rest = skel.get_bone_rest(_root).origin
	var root_origin: Vector3 = skel.get_bone_global_rest(_root).origin
	for i: int in _rim + _trail:
		_rest[i] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
		# A positive angle about up x outward swings the tip down and in: a squeeze.
		var out: Vector3 = skel.get_bone_global_rest(i).origin - root_origin
		out.y = 0.0
		if out.length() < 0.0001:
			out = Vector3.RIGHT
		var world_axis: Vector3 = Vector3.UP.cross(out.normalized())
		var parent: int = skel.get_bone_parent(i)
		var parent_basis: Basis = skel.get_bone_global_rest(parent).basis if parent >= 0 else Basis.IDENTITY
		_axis[i] = (parent_basis.inverse() * world_axis).normalized()
	# Each instance starts at a random phase so a swarm does not pulse in step.
	_phase = randf() * TAU
	ready_ok = true
	return true


## 0 to 1 squeeze at a phase: rises over `squeeze_share` of the cycle, then relaxes over the rest.
static func contraction(t: PulseTuning, phase: float) -> float:
	var u: float = fposmod(phase, TAU) / TAU
	var d: float = clampf(t.squeeze_share, 0.01, 0.99)
	var w: float = 0.5 * u / d if u < d else 0.5 + 0.5 * (u - d) / (1.0 - d)
	return 0.5 - 0.5 * cos(TAU * w)


## Pulses per second at an intensity.
static func frequency(t: PulseTuning, intensity_: float) -> float:
	return lerpf(t.min_frequency, t.max_frequency, clampf(intensity_, 0.0, 1.0))


## Share of full amplitude at an intensity.
static func amplitude(t: PulseTuning, intensity_: float) -> float:
	return lerpf(t.min_amplitude, 1.0, clampf(intensity_, 0.0, 1.0))


## Rim bend (radians) at a phase.
static func rim_angle(t: PulseTuning, phase: float, intensity_: float) -> float:
	return deg_to_rad(t.rim_deg) * amplitude(t, intensity_) * contraction(t, phase)


## Body height offset (m) at a phase: up with the squeeze, a little below rest between pulses.
static func bob(t: PulseTuning, phase: float, intensity_: float) -> float:
	var c: float = contraction(t, phase)
	return amplitude(t, intensity_) * (t.bob_height * c - t.sink_height * (1.0 - c))


## Swing (radians) of the trailing bone `depth` bones along its chain: it lags the pulse and swings wider toward the tip.
static func trail_angle(t: PulseTuning, depth: int, phase: float, intensity_: float) -> float:
	var reach: float = float(depth + 1) / float(maxi(t.trail_chain_length, 1))
	return deg_to_rad(t.trail_deg) * amplitude(t, intensity_) * reach \
		* contraction(t, phase - TAU * t.trail_lag * float(depth + 1))


func set_intensity(v: float) -> void:
	intensity = clampf(v, 0.0, 1.0)


func get_phase() -> float:
	return _phase


func set_phase(p: float) -> void:
	_phase = fposmod(p, TAU)


## Advance the pulse clock by `delta` seconds.
func advance(delta: float) -> void:
	_phase = fmod(_phase + TAU * frequency(tuning, intensity) * delta, TAU)


## Write the pose for the current phase to the skeleton.
func pose() -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null or not ready_ok:
		return
	skel.set_bone_pose_position(_root, _root_rest + Vector3.UP * bob(tuning, _phase, intensity))
	for i: int in _rim:
		_swing(skel, i, rim_angle(tuning, _phase, intensity))
	for k: int in _trail.size():
		_swing(skel, _trail[k], trail_angle(tuning, _trail_depth[k], _phase, intensity) - deg_to_rad(tuning.trail_splay_deg))


func _swing(skel: Skeleton3D, bone: int, angle: float) -> void:
	skel.set_bone_pose_rotation(bone, Quaternion(_axis[bone] as Vector3, angle) * (_rest[bone] as Quaternion))


func _process_modification() -> void:
	var now: int = Time.get_ticks_usec()
	var delta: float = 0.0 if _last_usec == 0 else minf(float(now - _last_usec) / 1.0e6, 0.1)
	_last_usec = now
	advance(delta)
	pose()
