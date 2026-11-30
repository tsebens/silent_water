class_name SeaCucumberCreeper
extends Node3D
## Procedural body ripple and a very slow creep for the rigged sea cucumber. A wave of lift travels along the spine from
## tail to head; `intensity` (0 to 1) scales its height and the creep speed. The wave is built as a cumulative nose-up
## angle per bone that is never negative, so the body only ever rises from the rest pose and its underside stays on or
## above Y=0. Bones are found by the names `tuning` builds, never by index. One pose per frame, no physics.

@export var tuning: SeaCucumberTuning = preload("res://src/creature/sea_cucumber_tuning.tres")

## 0 to 1: ripple height and creep speed.
var intensity: float = 0.0
## True once `setup()` found every bone.
var ready_ok: bool = false

var _skel: Skeleton3D = null
var _bones: Array[int] = []
var _rest: Dictionary = {}       ## bone index -> Quaternion
var _lift_axis: Dictionary = {}  ## bone index -> Vector3, bone-local axis whose positive turn lifts the head end
var _up_skel: Vector3 = Vector3.UP  ## world up in skeleton space
var _phase: float = 0.0
var _heading: Vector3 = Vector3.BACK ## creep direction in this node's space


func _ready() -> void:
	var found: Array[Node] = find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("SeaCucumberCreeper: no Skeleton3D under %s" % name)
		return
	setup(found[0] as Skeleton3D)


## Find every bone by name. A missing bone is an error (push_error) and returns false.
func setup(skel: Skeleton3D) -> bool:
	ready_ok = false
	if tuning == null:
		tuning = SeaCucumberTuning.new()
	_skel = skel
	_bones.clear()
	_rest.clear()
	_lift_axis.clear()
	var missing: PackedStringArray = PackedStringArray()
	for i: int in tuning.bone_count:
		var n: String = tuning.spine_bone_format % i
		var b: int = skel.find_bone(n)
		if b < 0:
			missing.append(n)
		_bones.append(b)
	if not missing.is_empty():
		push_error("SeaCucumberCreeper: skeleton has no bone named %s" % ", ".join(missing))
		return false
	var to_self: Basis = (global_transform.affine_inverse() * skel.global_transform).basis
	var up_skel: Vector3 = (to_self.inverse() * Vector3.UP).normalized()
	var d: Vector3 = skel.get_bone_global_rest(_bones[-1]).origin - skel.get_bone_global_rest(_bones[0]).origin
	d = (d - up_skel * d.dot(up_skel)).normalized()
	_up_skel = up_skel
	var lift_skel: Vector3 = d.cross(up_skel).normalized()  # positive turn about it raises the head end
	for b: int in _bones:
		_rest[b] = skel.get_bone_rest(b).basis.get_rotation_quaternion()
		_lift_axis[b] = (skel.get_bone_global_rest(b).basis.inverse() * lift_skel).normalized()
	_heading = (to_self * d).normalized()
	# Each instance starts at a random phase so two cucumbers do not move in step.
	_phase = randf() * TAU
	ready_ok = true
	return true


func set_intensity(v: float) -> void:
	intensity = clampf(v, 0.0, 1.0)


func get_phase() -> float:
	return _phase


func set_phase(p: float) -> void:
	_phase = p


## Creep direction in this node's space (the way the mouth points).
func heading() -> Vector3:
	return _heading


func _process(delta: float) -> void:
	if not ready_ok:
		return
	var dt: float = minf(delta, 0.1)
	advance(dt)
	pose()
	position += (transform.basis.orthonormalized() * _heading) * creep_speed(tuning, intensity) * dt


## Advance the ripple clock by `delta` seconds.
func advance(delta: float) -> void:
	_phase = fmod(_phase + TAU * tuning.ripple_frequency * delta, TAU)


## Write the pose for the current clock and intensity to the skeleton.
func pose() -> void:
	if _skel == null or not ready_ok:
		return
	# Linear skin blending can dip a few millimetres under the floor between two bones, so the whole body rides a little
	# clear of it while rippling.
	var root: int = _bones[0]
	_skel.set_bone_pose_position(root, _skel.get_bone_rest(root).origin + _up_skel * tuning.floor_clearance * clampf(intensity, 0.0, 1.0))
	var prev: float = 0.0
	for i: int in _bones.size():
		var cum: float = cumulative_lift(tuning, i, _phase, intensity)
		var b: int = _bones[i]
		_skel.set_bone_pose_rotation(b, (_rest[b] as Quaternion) * Quaternion(_lift_axis[b] as Vector3, cum - prev))
		prev = cum


# ---- motion formulas (pure) -------------------------------------------------

## Creep speed (m/s) for an intensity input.
static func creep_speed(t: SeaCucumberTuning, intensity_in: float) -> float:
	return t.creep_speed * clampf(intensity_in, 0.0, 1.0)


static func _pick(a: PackedFloat32Array, i: int) -> float:
	return a[mini(i, a.size() - 1)]


## The lift (radians, nose up, never negative) of the spine at bone `index` relative to the rest pose: 0 to its peak,
## the wave lagging bone by bone.
static func cumulative_lift(t: SeaCucumberTuning, index: int, phase: float, intensity_in: float) -> float:
	var wave: float = 0.5 + 0.5 * sin(phase - TAU * t.lag_per_bone * float(index))
	return deg_to_rad(_pick(t.lift_deg, index)) * wave * clampf(intensity_in, 0.0, 1.0)
