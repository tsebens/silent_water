class_name SeaStarCrawler
extends Node3D
## Procedural arm flex and a very slow crawl for the rigged sea star. Arms curl independently, each on its own
## phase; `crawl` (0 to 1) glides the star the way `tuning.lead_arm` points, that arm lifting its tip and the
## others trailing. Bones are found by the names `tuning` builds, never by index. Arms only ever lift from the
## rest pose, so the underside stays on or above Y=0. One pose per frame, no physics.

@export var tuning: SeaStarTuning = preload("res://src/creature/sea_star_tuning.tres")

## 0 to 1: glide speed and the leading arm's lift.
var crawl: float = 0.0
## True once `setup()` found every bone.
var ready_ok: bool = false

var _skel: Skeleton3D = null
var _arms: Array[Array] = []        ## per arm, bone indices root end first
var _rest: Dictionary = {}          ## bone index -> Quaternion
var _lift_axis: Dictionary = {}     ## bone index -> Vector3, bone-local axis whose positive turn lifts the tip
var _up_axis: Dictionary = {}       ## bone index -> Vector3, bone-local vertical
var _flex: PackedFloat32Array = PackedFloat32Array()
var _step: float = 0.0
var _heading: Vector3 = Vector3.BACK ## glide direction in this node's space


func _ready() -> void:
	var found: Array[Node] = find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("SeaStarCrawler: no Skeleton3D under %s" % name)
		return
	setup(found[0] as Skeleton3D)


## Find every bone by name. A missing bone is an error (push_error) and returns false.
func setup(skel: Skeleton3D) -> bool:
	ready_ok = false
	if tuning == null:
		tuning = SeaStarTuning.new()
	_skel = skel
	_arms.clear()
	_rest.clear()
	_lift_axis.clear()
	_up_axis.clear()
	var missing: PackedStringArray = PackedStringArray()
	if skel.find_bone(String(tuning.root_bone)) < 0:
		missing.append(String(tuning.root_bone))
	for k: int in tuning.arm_count:
		var chain: Array[int] = []
		for i: int in tuning.bones_per_arm:
			var n: String = tuning.arm_bone_format % [k, i]
			var b: int = skel.find_bone(n)
			if b < 0:
				missing.append(n)
			chain.append(b)
		_arms.append(chain)
	if not missing.is_empty():
		push_error("SeaStarCrawler: skeleton has no bone named %s" % ", ".join(missing))
		return false
	var to_self: Basis = (global_transform.affine_inverse() * skel.global_transform).basis
	var up_skel: Vector3 = (to_self.inverse() * Vector3.UP).normalized()
	for k: int in _arms.size():
		var chain: Array[int] = _arms[k]
		var d: Vector3 = skel.get_bone_global_rest(chain[-1]).origin - skel.get_bone_global_rest(chain[0]).origin
		d = (d - up_skel * d.dot(up_skel)).normalized()
		var lift_skel: Vector3 = d.cross(up_skel).normalized()  # positive turn about it raises the tip
		for b: int in chain:
			var inv: Basis = skel.get_bone_global_rest(b).basis.inverse()
			_rest[b] = skel.get_bone_rest(b).basis.get_rotation_quaternion()
			_lift_axis[b] = (inv * lift_skel).normalized()
			_up_axis[b] = (inv * up_skel).normalized()
		if k == tuning.lead_arm:
			_heading = (to_self * d).normalized()
	# Each instance starts at a random phase so two stars do not move in step.
	_flex = PackedFloat32Array()
	for k: int in _arms.size():
		_flex.append(randf() * TAU)
	_step = randf() * TAU
	ready_ok = true
	return true


func set_crawl(c: float) -> void:
	crawl = clampf(c, 0.0, 1.0)


func get_phase(arm: int) -> float:
	return _flex[arm]


func set_phase(arm: int, p: float) -> void:
	_flex[arm] = p


func get_step_phase() -> float:
	return _step


func set_step_phase(p: float) -> void:
	_step = p


## Glide direction in this node's space (the way the leading arm points).
func heading() -> Vector3:
	return _heading


func _process(delta: float) -> void:
	if not ready_ok:
		return
	var dt: float = minf(delta, 0.1)
	advance(dt)
	pose()
	position += (transform.basis.orthonormalized() * _heading) * glide_speed(tuning, crawl) * dt


## Advance every clock by `delta` seconds.
func advance(delta: float) -> void:
	for k: int in _flex.size():
		_flex[k] = fmod(_flex[k] + TAU * tuning.flex_frequency * delta, TAU)
	_step = fmod(_step + TAU * tuning.step_frequency * crawl * delta, TAU)


## Write the pose for the current clocks to the skeleton.
func pose() -> void:
	if _skel == null or not ready_ok:
		return
	for k: int in _arms.size():
		var chain: Array[int] = _arms[k]
		for i: int in chain.size():
			var lift: float
			var yaw: float
			if k == tuning.lead_arm:
				lift = lead_lift(tuning, i, _flex[k], _step, crawl)
				yaw = side_bend(tuning, i, _flex[k])
			else:
				lift = trail_lift(tuning, i, chain.size(), _flex[k], _step, crawl)
				yaw = side_bend(tuning, i, _flex[k]) - deg_to_rad(tuning.trail_sweep_deg) * crawl * _sweep_sign(k)
			var b: int = chain[i]
			_skel.set_bone_pose_rotation(b, (_rest[b] as Quaternion) * Quaternion(_lift_axis[b] as Vector3, lift) * Quaternion(_up_axis[b] as Vector3, yaw))


## Trailing arms sweep back on both sides of the heading: arms on the left of it one way, the right the other.
func _sweep_sign(arm: int) -> float:
	var chain: Array[int] = _arms[arm]
	var lead: Array[int] = _arms[tuning.lead_arm]
	var to_arm: Vector3 = _skel.get_bone_global_rest(chain[-1]).origin - _skel.get_bone_global_rest(chain[0]).origin
	var to_lead: Vector3 = _skel.get_bone_global_rest(lead[-1]).origin - _skel.get_bone_global_rest(lead[0]).origin
	var up_skel: Vector3 = (((global_transform.affine_inverse() * _skel.global_transform).basis).inverse() * Vector3.UP).normalized()
	return signf(to_lead.cross(to_arm).dot(up_skel))


# ---- motion formulas (pure) -------------------------------------------------

## Glide speed (m/s) for a crawl input.
static func glide_speed(t: SeaStarTuning, crawl_in: float) -> float:
	return t.crawl_speed * clampf(crawl_in, 0.0, 1.0)


static func _pick(a: PackedFloat32Array, i: int) -> float:
	return a[mini(i, a.size() - 1)]


## Idle curl of arm bone `index` (radians, never negative): 0 to peak, so the tip only lifts from rest.
static func flex_lift(t: SeaStarTuning, index: int, phase: float) -> float:
	return deg_to_rad(_pick(t.lift_deg, index)) * (0.5 + 0.5 * sin(phase - TAU * t.lag_per_bone * float(index)))


## Sideways bend (radians, about the vertical) of arm bone `index`.
static func side_bend(t: SeaStarTuning, index: int, phase: float) -> float:
	return deg_to_rad(_pick(t.side_deg, index)) * sin(phase * t.side_ratio - TAU * t.lag_per_bone * float(index))


## Step envelope 0..1 from the step phase.
static func step_envelope(step_phase: float) -> float:
	return 0.5 + 0.5 * sin(step_phase)


## Leading arm bone lift: its idle curl plus the step lift, which scales with crawl.
static func lead_lift(t: SeaStarTuning, index: int, phase: float, step_phase: float, crawl_in: float) -> float:
	var c: float = clampf(crawl_in, 0.0, 1.0)
	return flex_lift(t, index, phase) + deg_to_rad(_pick(t.lead_lift_deg, index)) * c * step_envelope(step_phase)


## Trailing arm bone lift: its idle curl plus a small share of lift on the tip bone, in antiphase with the lead.
static func trail_lift(t: SeaStarTuning, index: int, count: int, phase: float, step_phase: float, crawl_in: float) -> float:
	var c: float = clampf(crawl_in, 0.0, 1.0)
	var extra: float = 0.0
	if index == count - 1:
		extra = deg_to_rad(t.trail_lift_deg) * c * (1.0 - step_envelope(step_phase))
	return flex_lift(t, index, phase) + extra
