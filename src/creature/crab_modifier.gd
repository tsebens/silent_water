class_name CrabModifier
extends SkeletonModifier3D
## Drives the crab's bones each frame, no physics: a sideways walk on eight legs in two alternating groups of
## four, with two-bone IK so stance feet stay on Y=0; carapace bob and idle shifts; slow, out-of-step claw
## fingers; a `raise()` threat pose; twitching eye stalks (none when `tuning.eye_sides` is empty). Add as a child of the Skeleton3D, or call
## `CrabModifier.attach(crab_root, tuning)`. Bones are found by the names `tuning` builds, never by index, and a
## missing one is an error. The asset's bones all have an identity rest basis, so skeleton space and every
## bone's rest frame agree; the maths below relies on that and `setup()` checks it.

const RIGHT: int = 1   ## walk toward the +X side (the `R` bones)
const LEFT: int = -1

@export var tuning: CrabTuning
## 0 to 1: the walk's rate and stride. At 0 the crab stands with only the idle shifts.
var speed: float = 0.0
## RIGHT or LEFT: the side the crab walks toward.
var direction: int = RIGHT
## True once `setup()` found every bone.
var ready_ok: bool = false

var _skel: Skeleton3D = null
var _carapace: int = -1
var _c0: Vector3 = Vector3.ZERO                 ## carapace rest origin, the pivot of its yaw
var _legs: Array[Dictionary] = []               ## see `_build_leg`
var _claws: Array[Dictionary] = []              ## per side: bones, lift axes, finger bone
var _eyes: Array[int] = []                      ## per side
var _phase: float = 0.0                         ## walk cycle, radians
var _idle: float = 0.0
var _finger: PackedFloat32Array = PackedFloat32Array()   ## per-side finger phase
var _raise_t: float = -1.0                      ## seconds since the raise began; negative when down
var _twitch_in: PackedFloat32Array = PackedFloat32Array() ## per eye: seconds to the next twitch
var _twitch_t: PackedFloat32Array = PackedFloat32Array()  ## per eye: seconds into a twitch; negative when still
var _twitch_dir: Array[Vector2] = []
var _last_usec: int = 0


## Make a modifier on the first Skeleton3D under `root`. Returns null (with push_error) on failure.
static func attach(root: Node, crab_tuning: CrabTuning = null) -> CrabModifier:
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("CrabModifier: no Skeleton3D under %s" % root.name)
		return null
	var skel: Skeleton3D = found[0] as Skeleton3D
	var m: CrabModifier = CrabModifier.new()
	m.tuning = crab_tuning if crab_tuning != null else CrabTuning.new()
	if not m.setup(skel):
		m.free()
		return null
	skel.add_child(m)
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
		tuning = CrabTuning.new()
	_skel = skel
	_legs.clear()
	_claws.clear()
	_eyes.clear()
	var missing: PackedStringArray = PackedStringArray()
	_carapace = _find(String(tuning.carapace_bone), missing)
	var legs_names: Array = []
	for si: int in tuning.sides.size():
		for k: int in tuning.leg_slots:
			var names: Array[int] = []
			for j: int in tuning.leg_segments:
				names.append(_find("leg%s%d_%d" % [tuning.sides[si], k, j], missing))
			legs_names.append([names, si, k])
		if tuning.claw_parts.is_empty():
			continue
		var bones: Array[int] = []
		for p: String in tuning.claw_parts:
			bones.append(_find("claw%s_%s" % [tuning.sides[si], p], missing))
		var finger: int = _find("claw%s_%s" % [tuning.sides[si], tuning.finger_part], missing)
		_claws.append({"bones": bones, "finger": finger, "axes": [] as Array[Vector3]})
	for e: String in tuning.eye_sides:
		_eyes.append(_find("eye%s" % e, missing))
	if not missing.is_empty():
		push_error("CrabModifier: skeleton has no bone named %s" % ", ".join(missing))
		return false
	if tuning.leg_segments != 3 and tuning.leg_segments != 4:
		push_error("CrabModifier: a leg needs 3 or 4 bones (two-bone IK on its last two)")
		return false
	_c0 = skel.get_bone_global_rest(_carapace).origin
	for e: Array in legs_names:
		_legs.append(_build_leg(e[0] as Array[int], e[1] as int, e[2] as int))
	for c: Dictionary in _claws:
		_claw_axes(c)
	# Each instance starts at a random phase so two crabs do not walk, drift or snip in step.
	_phase = randf() * TAU
	_idle = randf() * TAU
	_finger = PackedFloat32Array()
	_twitch_in = PackedFloat32Array()
	_twitch_t = PackedFloat32Array()
	_twitch_dir.clear()
	for si: int in tuning.sides.size():
		_finger.append(randf() * TAU)
	for ei: int in _eyes.size():
		_twitch_in.append(randf_range(tuning.twitch_gap_min, tuning.twitch_gap_max))
		_twitch_t.append(-1.0)
		_twitch_dir.append(Vector2.RIGHT)
	_raise_t = -1.0
	ready_ok = true
	return true


func _find(bone_name: String, missing: PackedStringArray) -> int:
	var i: int = _skel.find_bone(bone_name)
	if i < 0:
		missing.append(bone_name)
	return i


## One leg's rest geometry in skeleton space: `pts` = hip, the next joints and the foot tip (5 points), the segment
## lengths, and the knee-bend poles of the two IK stages. Slots 0 and 3 of the right side and 1 and 2 of the left walk
## together (left 1 and 3 with right 2 and 4, counting from 1): group 0 and group 1 are half a cycle apart.
func _build_leg(bones: Array[int], side: int, slot: int) -> Dictionary:
	var n: int = bones.size()
	var pts: Array[Vector3] = []
	for b: int in bones:
		pts.append(_skel.get_bone_global_rest(b).origin)
		if absf(_skel.get_bone_rest(b).basis.get_rotation_quaternion().angle_to(Quaternion.IDENTITY)) > 1e-4:
			push_warning("CrabModifier: bone %s has a rotated rest basis; the walk assumes none" % _skel.get_bone_name(b))
	if n == 3:
		var out: float = signf(pts[0].x) if absf(pts[0].x) > 1e-6 else 1.0
		pts.append(Vector3(pts[2].x + out * tuning.foot_reach.x, 0.0, pts[2].z + tuning.foot_reach.z))
	else:
		var shin: Vector3 = pts[3] - pts[2]
		pts.append(Vector3(pts[3].x + shin.x * tuning.tip_follow.x, 0.0, pts[3].z + shin.z * tuning.tip_follow.y))
	var lens: Array[float] = []
	for i: int in n:
		lens.append(pts[i].distance_to(pts[i + 1]))
	var group: int = (slot + side) % 2
	# The IK pair is the last two bones: hip.. for 4 bones the pair starts at joint 2, for 3 bones at joint 1.
	var k: int = n - 2
	return {"bones": bones, "pts": pts, "lens": lens, "group": group, "side": side,
		"pole0": bend_pole(pts[0], pts[1], pts[2]), "pole1": bend_pole(pts[k], pts[k + 1], pts[k + 2])}


func _claw_axes(c: Dictionary) -> void:
	var bones: Array[int] = c["bones"] as Array[int]
	var axes: Array[Vector3] = []
	for k: int in bones.size():
		var head: Vector3 = _skel.get_bone_global_rest(bones[k]).origin
		var next_b: int = bones[k + 1] if k + 1 < bones.size() else (c["finger"] as int)
		var d: Vector3 = _skel.get_bone_global_rest(next_b).origin - head
		# turning about dir x up raises the tip
		var ax: Vector3 = d.cross(Vector3.UP)
		axes.append(ax.normalized() if ax.length() > 1e-6 else Vector3.RIGHT)
	c["axes"] = axes


func set_speed(s: float) -> void:
	speed = clampf(s, 0.0, 1.0)


func set_direction(d: int) -> void:
	direction = RIGHT if d >= 0 else LEFT


func get_phase() -> float:
	return _phase


func set_phase(p: float) -> void:
	_phase = p


## Set the claw-finger phase of side `side` (0 = first of `tuning.sides`).
func set_finger_phase(side: int, p: float) -> void:
	_finger[side] = p


func get_finger_phase(side: int) -> float:
	return _finger[side]


func get_idle_phase() -> float:
	return _idle


func set_idle_phase(p: float) -> void:
	_idle = p


## Lift both claws into the threat pose, hold, then lower them.
func raise() -> void:
	_raise_t = 0.0


func is_raised() -> bool:
	return _raise_t >= 0.0


## Start a twitch of eye stalk `eye` toward a random direction.
func twitch_eye(eye: int) -> void:
	_twitch_t[eye] = 0.0
	_twitch_dir[eye] = Vector2.from_angle(randf() * TAU)


## Advance every clock by `delta` seconds.
func advance(delta: float) -> void:
	_phase = fmod(_phase + TAU * walk_frequency(tuning, speed) * delta, TAU)
	_idle = fmod(_idle + TAU * tuning.idle_frequency * delta, TAU)
	for si: int in _finger.size():
		var hz: float = tuning.finger_frequency[mini(si, tuning.finger_frequency.size() - 1)]
		_finger[si] = fmod(_finger[si] + TAU * hz * delta, TAU)
	for ei: int in _twitch_t.size():
		if _twitch_t[ei] >= 0.0:
			_twitch_t[ei] += delta
			if _twitch_t[ei] >= tuning.twitch_time:
				_twitch_t[ei] = -1.0
				_twitch_in[ei] = randf_range(tuning.twitch_gap_min, tuning.twitch_gap_max)
		else:
			_twitch_in[ei] -= delta
			if _twitch_in[ei] <= 0.0:
				twitch_eye(ei)
	if _raise_t >= 0.0:
		_raise_t += delta
		if _raise_t >= tuning.raise_rise_time + tuning.raise_hold_time + tuning.raise_fall_time:
			_raise_t = -1.0


## Write the pose for the current clocks to the skeleton.
func pose() -> void:
	if _skel == null or not ready_ok:
		return
	var gain: float = gait_gain(tuning, speed)
	var off: Vector3 = body_offset(tuning, _phase, _idle, gain)
	var qc: Quaternion = Quaternion(Vector3.UP, body_yaw(tuning, _idle, gain))
	_skel.set_bone_pose_position(_carapace, _c0 + off)
	_skel.set_bone_pose_rotation(_carapace, qc)
	for leg: Dictionary in _legs:
		_pose_leg(leg, off, qc, gain)
	var env: float = raise_envelope(tuning, _raise_t)
	for si: int in _claws.size():
		var c: Dictionary = _claws[si]
		var bones: Array[int] = c["bones"] as Array[int]
		var axes: Array[Vector3] = c["axes"] as Array[Vector3]
		for k: int in bones.size():
			var deg: float = tuning.raise_lift_deg[mini(k, tuning.raise_lift_deg.size() - 1)]
			_skel.set_bone_pose_rotation(bones[k], Quaternion(axes[k], deg_to_rad(deg) * env))
		var open_sign: float = tuning.finger_open_sign * (1.0 if si == 0 else -1.0)
		_skel.set_bone_pose_rotation(c["finger"] as int, Quaternion(Vector3.UP, open_sign * finger_angle(tuning, _finger[si], env)))
	for ei: int in _eyes.size():
		var tw: float = eye_twitch(tuning, _twitch_t[ei])
		var d: Vector2 = _twitch_dir[ei]
		_skel.set_bone_pose_rotation(_eyes[ei], Quaternion(Vector3.RIGHT, d.x * tw) * Quaternion(Vector3.BACK, d.y * tw))


## Solve one leg. Skeleton space throughout. The knee takes `knee_share` of the foot's move; two-bone IK then runs
## on the last two segments from there to the foot, so the tip lands exactly where the gait puts it.
func _pose_leg(leg: Dictionary, off: Vector3, qc: Quaternion, gain: float) -> void:
	var pts: Array[Vector3] = leg["pts"] as Array[Vector3]
	var lens: Array[float] = leg["lens"] as Array[float]
	var bones: Array[int] = leg["bones"] as Array[int]
	var u: float = leg_cycle(_phase, leg["group"] as int)
	var foot: Vector2 = foot_offset(tuning, u, direction, gain, speed)
	var n: int = bones.size()
	var axis: Vector3 = Vector3.BACK if tuning.travel_forward else Vector3.RIGHT
	var tip: Vector3 = pts[n] + axis * foot.x + Vector3(0.0, foot.y, 0.0)
	var hip: Vector3 = _carry(pts[0], off, qc)
	var j: Array[Vector3] = []
	j.resize(n + 1)
	j[0] = hip
	var reach: Vector3
	if n == 4:
		var knee_goal: Vector3 = _carry(pts[2], off, qc) + (tip - _carry(pts[4], off, qc)) * tuning.knee_share
		knee_goal = hip + (knee_goal - hip).limit_length(lens[0] + lens[1] - 1e-5)
		j[1] = two_bone(hip, knee_goal, lens[0], lens[1], qc * (leg["pole0"] as Vector3))
		j[2] = knee_goal
		reach = j[2] + (tip - j[2]).limit_length(lens[2] + lens[3] - 1e-5)
		j[3] = two_bone(j[2], reach, lens[2], lens[3], qc * (leg["pole1"] as Vector3))
		j[4] = reach
	else:
		# The first bone swings toward the knee goal at its own length; the last two reach the foot by IK.
		var knee_goal: Vector3 = _carry(pts[1], off, qc) + (tip - _carry(pts[3], off, qc)) * tuning.knee_share
		j[1] = hip + (knee_goal - hip).normalized() * lens[0]
		reach = j[1] + (tip - j[1]).limit_length(lens[1] + lens[2] - 1e-5)
		j[2] = two_bone(j[1], reach, lens[1], lens[2], qc * (leg["pole1"] as Vector3))
		j[3] = reach
	var parent_q: Quaternion = qc
	for i: int in n:
		var rest_dir: Vector3 = (pts[i + 1] - pts[i]).normalized()
		var new_dir: Vector3 = (j[i + 1] - j[i]).normalized()
		var q: Quaternion = Quaternion(qc * rest_dir, new_dir) * qc
		_skel.set_bone_pose_rotation(bones[i], parent_q.inverse() * q)
		parent_q = q


func _carry(p: Vector3, off: Vector3, qc: Quaternion) -> Vector3:
	return _c0 + qc * (p - _c0) + off


func _process_modification() -> void:
	var now: int = Time.get_ticks_usec()
	var delta: float = 0.0 if _last_usec == 0 else minf(float(now - _last_usec) / 1.0e6, 0.1)
	_last_usec = now
	advance(delta)
	pose()


# ---- motion formulas (pure) -------------------------------------------------

## 0 at speed 0, 1 from `walk_fade_speed` up: scales stride, lift and bob so the crab settles to idle.
static func gait_gain(t: CrabTuning, speed: float) -> float:
	return smoothstep(0.0, t.walk_fade_speed, clampf(speed, 0.0, 1.0))


## Walk cycle rate (Hz): zero while standing.
static func walk_frequency(t: CrabTuning, speed: float) -> float:
	var s: float = clampf(speed, 0.0, 1.0)
	return lerpf(t.walk_frequency_min, t.walk_frequency_max, s) * gait_gain(t, s)


## Cycle fraction 0..1 of a leg: group 1 lags group 0 by half a cycle. 0..0.5 is stance, 0.5..1 swing.
static func leg_cycle(phase: float, group: int) -> float:
	return fposmod(phase / TAU + 0.5 * float(group), 1.0)


## Foot displacement from its rest tip: x (m, along X, signed by `dir`) and y (m, lift). In stance the foot slides back
## linearly (the body moves toward `dir`); in swing it eases forward with a sine lift.
static func foot_offset(t: CrabTuning, u: float, dir: int, gain: float, speed: float) -> Vector2:
	var half: float = 0.5 * t.stride * lerpf(t.stride_slow_share, 1.0, clampf(speed, 0.0, 1.0)) * gain
	var d: float = 1.0 if dir >= 0 else -1.0
	if u < 0.5:
		return Vector2(d * half * (1.0 - 4.0 * u), 0.0)
	var s: float = (u - 0.5) * 2.0
	return Vector2(d * half * (2.0 * smoothstep(0.0, 1.0, s) - 1.0), t.lift * gain * sin(PI * s))


## Carapace translation: a bob with each step (two per cycle), and the idle sway fading out as the walk comes in.
static func body_offset(t: CrabTuning, phase: float, idle_phase: float, gain: float) -> Vector3:
	return Vector3(t.idle_sway * (1.0 - gain) * sin(idle_phase), t.bob * gain * cos(2.0 * phase), 0.0)


## Carapace yaw (radians): the idle shift on its own slower beat.
static func body_yaw(t: CrabTuning, idle_phase: float, gain: float) -> float:
	return deg_to_rad(t.idle_yaw_deg) * (1.0 - gain) * sin(idle_phase * 0.6 + 1.0)


## Opening (radians) of a claw finger: slow breathing between min and max, raised toward the threat opening by `env`.
static func finger_angle(t: CrabTuning, finger_phase: float, env: float) -> float:
	var breath: float = lerpf(t.finger_min_deg, t.finger_max_deg, 0.5 + 0.5 * sin(finger_phase))
	return deg_to_rad(lerpf(breath, t.raise_finger_deg, env))


## Raise envelope 0..1 at `raise_t` seconds after `raise()`: smooth rise, hold, smooth fall. 0 when negative or past the end.
static func raise_envelope(t: CrabTuning, raise_t: float) -> float:
	if raise_t < 0.0:
		return 0.0
	if raise_t < t.raise_rise_time:
		return smoothstep(0.0, 1.0, raise_t / maxf(t.raise_rise_time, 0.0001))
	var held: float = raise_t - t.raise_rise_time
	if held < t.raise_hold_time:
		return 1.0
	var f: float = (held - t.raise_hold_time) / maxf(t.raise_fall_time, 0.0001)
	return 1.0 - smoothstep(0.0, 1.0, f) if f < 1.0 else 0.0


## Eye-stalk twitch size (radians) `twitch_t` seconds into a twitch; 0 when negative.
static func eye_twitch(t: CrabTuning, twitch_t: float) -> float:
	if twitch_t < 0.0 or twitch_t >= t.twitch_time:
		return 0.0
	var s: float = sin(PI * twitch_t / maxf(t.twitch_time, 0.0001))
	return deg_to_rad(t.twitch_deg) * s * s


## Unit vector, perpendicular to the line root-end, toward which the middle joint of rest chain root-mid-end sits.
static func bend_pole(root: Vector3, mid: Vector3, end: Vector3) -> Vector3:
	var line: Vector3 = (end - root).normalized()
	var v: Vector3 = (mid - root)
	var perp: Vector3 = v - line * v.dot(line)
	return perp.normalized() if perp.length() > 1e-6 else Vector3.UP


## Middle joint of a two-bone chain from `root` to `target` (lengths l1, l2), bent toward `pole`. A target out of reach
## is taken at the nearest reachable point.
static func two_bone(root: Vector3, target: Vector3, l1: float, l2: float, pole: Vector3) -> Vector3:
	var to: Vector3 = target - root
	var d: float = clampf(to.length(), absf(l1 - l2) + 1e-5, l1 + l2 - 1e-5)
	var dir: Vector3 = to.normalized() if to.length() > 1e-9 else pole
	var a: float = (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h: float = sqrt(maxf(l1 * l1 - a * a, 0.0))
	var perp: Vector3 = pole - dir * pole.dot(dir)
	perp = perp.normalized() if perp.length() > 1e-6 else dir.cross(Vector3.RIGHT).normalized()
	return root + dir * a + perp * h
