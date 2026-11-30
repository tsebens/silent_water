class_name OctopusMover
extends Node
## Drives the octopus's bones procedurally every frame: eight arms that curl and uncurl with a slow wave travelling root
## to tip, a mantle that swells and settles, and a `crawl` input (0 to 1) that reaches the leading arms forward and pulls
## the body after them. Add it as a child of the octopus scene's root, or call `OctopusMover.attach(octopus, tuning)`.
## Bones are found by the names `tuning` builds, never by index; a missing node or bone is an error and `setup()`
## returns false. Arms only ever curl upward from their rest pose, which lies on or above Y=0, so they never sink into
## the seabed. Every asset bone has an identity rest basis. Motion maths is in the static functions below.

@export var tuning: OctopusTuning

## 0 to 1: how hard the octopus crawls. At 0 the arms flow idly.
var crawl: float = 0.0
## True once `setup()` found every bone.
var ready_ok: bool = false

var _body_skel: Skeleton3D = null
var _body: int = -1
var _body_rest: Vector3 = Vector3.ZERO
var _mantle: Array[int] = []
var _arms: Array[Dictionary] = []   ## per arm: `skel`, `bones` (indices), `lead` (0..1), `yaw` (radians to straight ahead)
var _wave: float = 0.0              ## arm curl clock, radians
var _breath: float = 0.0
var _crawl_phase: float = 0.0


## Make a mover under `root`. Returns null (with push_error) on failure.
static func attach(root: Node3D, octopus_tuning: OctopusTuning = null) -> OctopusMover:
	var m: OctopusMover = OctopusMover.new()
	m.tuning = octopus_tuning if octopus_tuning != null else OctopusTuning.new()
	if not m.setup(root):
		m.free()
		return null
	root.add_child(m)
	return m


func _ready() -> void:
	if not ready_ok:
		var p: Node3D = get_parent() as Node3D
		if p != null:
			setup(p)


func _process(delta: float) -> void:
	if ready_ok:
		advance(minf(delta, 0.1))
		pose()


## Find every node and bone by name under `root`. Anything missing is an error (push_error); returns false.
func setup(root: Node3D) -> bool:
	ready_ok = false
	if tuning == null:
		tuning = load("res://src/creature/octopus_tuning.tres") as OctopusTuning
	_arms.clear()
	_mantle.clear()
	var missing: PackedStringArray = PackedStringArray()
	_body_skel = _skeleton_of(root, String(tuning.body_node), missing)
	if _body_skel != null:
		_body = _find(_body_skel, String(tuning.body_bone), missing)
		for n: String in tuning.mantle_bones:
			_mantle.append(_find(_body_skel, n, missing))
	for k: int in tuning.arm_count:
		var node_name: String = "%s%d" % [tuning.arm_node_prefix, k]
		var skel: Skeleton3D = _skeleton_of(root, node_name, missing)
		if skel == null:
			continue
		var bones: Array[int] = []
		for j: int in tuning.arm_bone_count:
			bones.append(_find(skel, "%s%d" % [tuning.arm_bone_prefix, j], missing))
		var inst: Node3D = root.get_node(node_name) as Node3D
		var dir: Vector3 = inst.transform.basis * Vector3.RIGHT
		var fwd: Vector3 = inst.transform.basis.inverse() * Vector3.BACK
		_arms.append({"skel": skel, "bones": bones, "lead": lead_weight(tuning, dir.z),
			"yaw": atan2(-fwd.z, fwd.x)})
	if not missing.is_empty():
		push_error("OctopusMover: missing %s" % ", ".join(missing))
		return false
	_body_rest = _body_skel.get_bone_rest(_body).origin
	# A random start so two octopuses never breathe, curl or crawl in step.
	_wave = randf() * TAU
	_breath = randf() * TAU
	_crawl_phase = randf() * TAU
	ready_ok = true
	return true


func _skeleton_of(root: Node, node_name: String, missing: PackedStringArray) -> Skeleton3D:
	var n: Node = root.get_node_or_null(node_name)
	var found: Array[Node] = []
	if n != null:
		found = n.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		missing.append("node %s (with a Skeleton3D)" % node_name)
		return null
	return found[0] as Skeleton3D


func _find(skel: Skeleton3D, bone_name: String, missing: PackedStringArray) -> int:
	var i: int = skel.find_bone(bone_name)
	if i < 0:
		missing.append("bone %s" % bone_name)
	return i


func set_crawl(c: float) -> void:
	crawl = clampf(c, 0.0, 1.0)


func get_phase() -> float:
	return _wave


func set_phase(p: float) -> void:
	_wave = p


func get_breath_phase() -> float:
	return _breath


func set_breath_phase(p: float) -> void:
	_breath = p


func get_crawl_phase() -> float:
	return _crawl_phase


func set_crawl_phase(p: float) -> void:
	_crawl_phase = p


## Advance every clock by `delta` seconds.
func advance(delta: float) -> void:
	_wave = fmod(_wave + TAU * tuning.arm_frequency * delta, TAU)
	_breath = fmod(_breath + TAU * tuning.breath_frequency * delta, TAU)
	_crawl_phase = fmod(_crawl_phase + TAU * tuning.crawl_frequency * crawl * delta, TAU)


## Write the pose for the current clocks to the skeletons.
func pose() -> void:
	if not ready_ok:
		return
	_body_skel.set_bone_pose_position(_body, _body_rest + body_offset(tuning, _crawl_phase, crawl))
	for i: int in _mantle.size():
		_body_skel.set_bone_pose_scale(_mantle[i], Vector3.ONE * breath_scale(tuning, i, _breath))
	for k: int in _arms.size():
		var a: Dictionary = _arms[k]
		var skel: Skeleton3D = a["skel"] as Skeleton3D
		var bones: Array[int] = a["bones"] as Array[int]
		var lead: float = a["lead"] as float
		var ph: float = arm_phase(tuning, k, _wave)
		for j: int in bones.size():
			var q: Quaternion = Quaternion(Vector3.BACK, curl_angle(tuning, j, ph, crawl, lead) + reach_angle(tuning, j, k, _crawl_phase, crawl, lead))
			if j == 0:
				q = Quaternion(Vector3.UP, lead_yaw(tuning, a["yaw"] as float, crawl, lead)) * q
			skel.set_bone_pose_rotation(bones[j], q)


# ---- motion formulas (pure) -------------------------------------------------

static func _pick(a: PackedFloat32Array, i: int) -> float:
	return 0.0 if a.is_empty() else a[clampi(i, 0, a.size() - 1)]


## Curl clock of arm `k` given the octopus's clock: every arm has its own phase.
static func arm_phase(t: OctopusTuning, k: int, wave: float) -> float:
	return wave + t.arm_phase_step * float(k)


## How much arm direction forward part `dir_z` leads: 0 for arms to the side or behind, 1 for those straight ahead.
static func lead_weight(t: OctopusTuning, dir_z: float) -> float:
	return smoothstep(t.lead_min, t.lead_full, dir_z)


## Curl (radians, never negative) of bone `j` of an arm at clock `phase`: a wave from root to tip, bigger toward the tip,
## giving way as a leading arm stretches out to crawl.
static func curl_angle(t: OctopusTuning, j: int, phase: float, crawl_amount: float, lead: float) -> float:
	var wave: float = 0.5 + 0.5 * sin(phase - TAU * t.wave_lag * float(j))
	var stretch: float = 1.0 - t.crawl_uncurl * clampf(crawl_amount, 0.0, 1.0) * lead
	return deg_to_rad(_pick(t.curl_deg, j)) * wave * stretch


## Lift (radians, never negative) of bone `j` of leading arm `k` while it reaches: each arm reaches in its own turn.
static func reach_angle(t: OctopusTuning, j: int, k: int, crawl_phase: float, crawl_amount: float, lead: float) -> float:
	var reach: float = maxf(0.0, sin(crawl_phase - t.crawl_arm_step * float(k)))
	return deg_to_rad(_pick(t.reach_lift_deg, j)) * reach * clampf(crawl_amount, 0.0, 1.0) * lead


## Turn (radians, about +Y) of a leading arm's root toward straight ahead; `to_front` is the turn that would point it there.
static func lead_yaw(t: OctopusTuning, to_front: float, crawl_amount: float, lead: float) -> float:
	var limit: float = deg_to_rad(t.lead_yaw_max_deg)
	return clampf(to_front * t.lead_swing, -limit, limit) * clampf(crawl_amount, 0.0, 1.0) * lead


## Mantle bone `i` scale: it swells and settles, each bone a little behind the one before.
static func breath_scale(t: OctopusTuning, i: int, breath: float) -> float:
	return 1.0 + _pick(t.breath_amount, i) * sin(breath - t.breath_lag * float(i))


## Body translation: pulled forward (+Z) after the reaching arms, nothing at crawl 0.
static func body_offset(t: OctopusTuning, crawl_phase: float, crawl_amount: float) -> Vector3:
	return Vector3(0.0, 0.0, t.pull * clampf(crawl_amount, 0.0, 1.0) * (0.5 + 0.5 * sin(crawl_phase - t.pull_lag)))
