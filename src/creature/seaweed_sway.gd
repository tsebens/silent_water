@tool
class_name SeaweedSway
extends Node
## Procedural sway for the rigged seaweed clump. Add it as a child of the seaweed scene's root; it finds the Skeleton3D
## under its parent and drives each stipe's bones by the names in `tuning`, never by index. A slow wave runs from base to
## tip of every stipe, each with its own phase and period; a `current` leans the clump downstream, enlarges and speeds
## the sway and roughens the tip flutter. The root bone is never written. The motion maths is in the static functions
## below (angles in radians, `phase` in radians, `strength` 0..1), so tests need no scene.

@export var tuning: SeaweedSwayTuning = preload("res://src/creature/seaweed_sway_tuning.tres")

## True once `setup()` found every bone.
var ready_ok: bool = false

var skel: Skeleton3D = null
var _bones: Array[Array] = []               ## per stipe, bone indices base first
var _phase: PackedFloat32Array = PackedFloat32Array()   ## per stipe
var _rest_q: Dictionary = {}                ## bone index -> Quaternion
var _rest_g: Dictionary = {}                ## bone index -> Basis, global rest
var _up: Vector3 = Vector3.UP               ## skeleton space
var _to_skel: Basis = Basis.IDENTITY
var _current_dir: Vector3 = Vector3.ZERO    ## parent's space
var _current_strength: float = 0.0


# ---- motion maths (pure) ----------------------------------------------------------------------------------------

static func _pick(a: PackedFloat32Array, i: int) -> float:
	if a.is_empty():
		return 0.0
	return a[clampi(i, 0, a.size() - 1)]


## Sway frequency (Hz) of stipe `k`: faster in a stronger current, and slightly different for every stipe.
static func stipe_frequency(t: SeaweedSwayTuning, k: int, strength: float) -> float:
	var mid: float = float(t.stipe_count - 1) * 0.5
	var spread: float = 0.0 if mid <= 0.0 else (float(k) - mid) / mid
	return t.sway_frequency * (1.0 + t.current_frequency_gain * clampf(strength, 0.0, 1.0)) * (1.0 + t.period_spread * spread)


## Starting phase offset of stipe `k` from the clump's phase.
static func stipe_phase_offset(t: SeaweedSwayTuning, k: int) -> float:
	return t.stipe_phase_step * float(k)


## Phase of bone `i` of a stipe whose own phase is `phase`: it lags the bone below, so the wave runs base to tip.
static func bone_phase(t: SeaweedSwayTuning, i: int, phase: float) -> float:
	return phase - TAU * t.bone_lag * float(i)


## Sway angle of bone `i` of a stipe, about the horizontal axis across the current.
static func sway_angle(t: SeaweedSwayTuning, i: int, phase: float, strength: float) -> float:
	var s: float = clampf(strength, 0.0, 1.0)
	return deg_to_rad(_pick(t.sway_deg, i)) * (1.0 + t.current_sway_gain * s) * sin(bone_phase(t, i, phase))


## Downstream lean angle of bone `i`.
static func lean_angle(t: SeaweedSwayTuning, i: int, strength: float) -> float:
	return deg_to_rad(_pick(t.lean_deg, i)) * clampf(strength, 0.0, 1.0)


## Extra tip flutter angle of bone `i`.
static func flutter_angle(t: SeaweedSwayTuning, i: int, phase: float, strength: float) -> float:
	var s: float = clampf(strength, 0.0, 1.0)
	return deg_to_rad(_pick(t.flutter_deg, i)) * (1.0 + t.current_flutter_gain * s) * sin(bone_phase(t, i, phase) * t.flutter_ratio + 1.7)


## Total bend of bone `i` (lean + sway + flutter), positive toward downstream.
static func bend_angle(t: SeaweedSwayTuning, i: int, phase: float, strength: float) -> float:
	return lean_angle(t, i, strength) + sway_angle(t, i, phase, strength) + flutter_angle(t, i, phase, strength)


## Unit horizontal direction the bend leans toward: `downstream` flattened, or the tuning's rest direction when it
## has no horizontal part. `up` is the skeleton-space up.
static func bend_direction(t: SeaweedSwayTuning, downstream: Vector3, up: Vector3) -> Vector3:
	var d: Vector3 = downstream - up * downstream.dot(up)
	if d.length_squared() < 0.000001:
		d = t.rest_direction - up * t.rest_direction.dot(up)
	if d.length_squared() < 0.000001:
		return Vector3.ZERO
	return d.normalized()


## Rotation axis (skeleton space) whose positive turn bends an upright bone toward `dir`.
static func bend_axis(up: Vector3, dir: Vector3) -> Vector3:
	return up.cross(dir)


# ---- node -----------------------------------------------------------------------------------------------------------

func _ready() -> void:
	var host: Node = get_parent()
	if host == null:
		push_error("SeaweedSway: no parent")
		return
	var found: Array[Node] = host.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("SeaweedSway: no Skeleton3D under %s" % host.name)
		return
	setup(found[0] as Skeleton3D)


## Find every bone by name. A missing bone is an error (push_error) and returns false. Starts at a random phase.
func setup(p_skel: Skeleton3D) -> bool:
	skel = p_skel
	ready_ok = false
	if tuning == null:
		tuning = SeaweedSwayTuning.new()
	_bones.clear()
	_rest_q.clear()
	_rest_g.clear()
	var missing: PackedStringArray = PackedStringArray()
	for k: int in tuning.stipe_count:
		var chain: Array[int] = []
		for i: int in tuning.bones_per_stipe:
			var name: String = tuning.bone_format % [k, i]
			var b: int = skel.find_bone(name)
			if b < 0:
				missing.append(name)
			chain.append(b)
		_bones.append(chain)
	if not missing.is_empty():
		push_error("SeaweedSway: skeleton has no bone named %s" % ", ".join(missing))
		return false
	var host: Node3D = get_parent() as Node3D
	var to_host: Basis = Basis.IDENTITY if host == null else (host.global_transform.affine_inverse() * skel.global_transform).basis
	_to_skel = to_host.inverse()
	_up = (_to_skel * Vector3.UP).normalized()
	for chain: Array[int] in _bones:
		for b: int in chain:
			_rest_q[b] = skel.get_bone_rest(b).basis.get_rotation_quaternion()
			_rest_g[b] = skel.get_bone_global_rest(b).basis
	set_start_phase(randf() * TAU)
	ready_ok = true
	return true


## Set the clump's start phase; each stipe gets its own offset from it.
func set_start_phase(p: float) -> void:
	_phase.resize(tuning.stipe_count)
	for k: int in tuning.stipe_count:
		_phase[k] = fmod(p + stipe_phase_offset(tuning, k), TAU)


func get_phase(k: int) -> float:
	return _phase[k]


## The current: a direction in the parent's space (only its horizontal part counts) and a strength 0..1.
func set_current(direction: Vector3, strength: float) -> void:
	_current_dir = direction
	_current_strength = clampf(strength, 0.0, 1.0)


func _process(delta: float) -> void:
	if not ready_ok:
		return
	advance(minf(delta, 0.1))
	pose()


## Advance every stipe's phase by `delta` seconds.
func advance(delta: float) -> void:
	for k: int in _phase.size():
		_phase[k] = fmod(_phase[k] + TAU * stipe_frequency(tuning, k, _current_strength) * delta, TAU)


## The skeleton-space axis the bones bend about now, or ZERO.
func current_axis() -> Vector3:
	var dir: Vector3 = bend_direction(tuning, _to_skel * _current_dir, _up)
	return Vector3.ZERO if dir == Vector3.ZERO else bend_axis(_up, dir)


## Write the pose for the current state to the skeleton.
func pose() -> void:
	if not ready_ok:
		return
	var axis: Vector3 = current_axis()
	if axis == Vector3.ZERO:
		return
	for k: int in _bones.size():
		var chain: Array[int] = _bones[k]
		for i: int in chain.size():
			var b: int = chain[i]
			var q: Quaternion = Quaternion(axis, bend_angle(tuning, i, _phase[k], _current_strength))
			var g: Basis = _rest_g[b]
			var local: Basis = g.inverse() * Basis(q) * g
			skel.set_bone_pose_rotation(b, (_rest_q[b] as Quaternion) * local.get_rotation_quaternion())
