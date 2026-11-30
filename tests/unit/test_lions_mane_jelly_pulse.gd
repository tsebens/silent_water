extends TestCase
## The lion's mane jelly's PulseTuning drives its bones by name through PulseModifier.

const JELLY: String = "res://assets/models/organics/lions_mane_jelly/lions_mane_jelly.tscn"
const TUNING: String = "res://src/creature/lions_mane_jelly_pulse_tuning.tres"


func _make() -> Array:
	var root: Node3D = (load(JELLY) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var m: PulseModifier = PulseModifier.attach(root, load(TUNING) as PulseTuning)
	return [root, m]


func _skel(root: Node3D) -> Skeleton3D:
	return root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_slower_than_than_moon_jelly() -> void:
	var c: PulseTuning = load(TUNING) as PulseTuning
	var m: PulseTuning = load("res://src/creature/moon_jelly_pulse_tuning.tres") as PulseTuning
	expect(c.max_frequency < m.max_frequency, "slower pulse")
	expect(c.trail_deg > m.trail_deg, "wider trailing swing")


func test_every_bone_found_and_bones_move_at_a_time_and_setting() -> void:
	var made: Array = _make()
	var root: Node3D = made[0] as Node3D
	var m: PulseModifier = made[1] as PulseModifier
	expect(m != null and m.ready_ok, "every bone found")
	var sk: Skeleton3D = _skel(root)
	var t: PulseTuning = load(TUNING) as PulseTuning
	m.set_intensity(1.0)
	var rim: int = sk.find_bone("rim_5")
	var arm: int = sk.find_bone("tent2_3")
	var tip: int = sk.find_bone("tent5_4")
	m.set_phase(0.0)
	m.pose()
	var rim0: Quaternion = sk.get_bone_pose_rotation(rim)
	m.set_phase(TAU * t.squeeze_share)
	m.pose()
	expect_near(sk.get_bone_pose_rotation(rim).angle_to(rim0), deg_to_rad(t.rim_deg), 0.001)
	# The tips lag the squeeze by most of a cycle, so check them late in it.
	m.set_phase(TAU * 0.9)
	m.pose()
	expect(sk.get_bone_pose_rotation(arm) != sk.get_bone_rest(arm).basis.get_rotation_quaternion(), "tentacle trails")
	expect(sk.get_bone_pose_rotation(tip) != sk.get_bone_rest(tip).basis.get_rotation_quaternion(), "tip trails")
	m.set_phase(TAU * t.squeeze_share)
	m.set_intensity(0.0)
	m.pose()
	expect(sk.get_bone_pose_rotation(rim).angle_to(rim0) < deg_to_rad(t.rim_deg), "lower intensity, smaller squeeze")
	root.queue_free()


func test_two_phases_differ() -> void:
	var a: Array = _make()
	var b: Array = _make()
	var pa: PulseModifier = a[1] as PulseModifier
	var pb: PulseModifier = b[1] as PulseModifier
	pa.set_intensity(1.0)
	pb.set_intensity(1.0)
	pa.set_phase(0.3)
	pb.set_phase(2.0)
	pa.pose()
	pb.pose()
	var i: int = _skel(a[0] as Node3D).find_bone("rim_0")
	expect(_skel(a[0] as Node3D).get_bone_pose_rotation(i) != _skel(b[0] as Node3D).get_bone_pose_rotation(i), "different phases differ")
	(a[0] as Node3D).queue_free()
	(b[0] as Node3D).queue_free()


func test_missing_bone_fails_loudly() -> void:
	var t: PulseTuning = (load(TUNING) as PulseTuning).duplicate() as PulseTuning
	t.rim_bones = PackedStringArray(["rim_0", "no_such_bone"])
	var root: Node3D = (load(JELLY) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var m: PulseModifier = PulseModifier.new()
	m.tuning = t
	expect(not m.setup(_skel(root)), "setup reports the missing bone")
	expect(not m.ready_ok, "not ready")
	m.free()
	root.queue_free()


## Splay: the chains' swing keeps its size and timing, but never crosses the centre line.
const TRAIL_DEG: float = 16.0
const TRAIL_LAG: float = 0.14
const NEARLY_MEETING: float = 0.15   ## innermost distance (m) of any tentacle bone from the centre line, at most
const MIN_CLEARANCE: float = 0.005   ## ... and at least this, so nothing touches or crosses it


func test_tuning_amplitude_and_timing_unchanged() -> void:
	var t: PulseTuning = load(TUNING) as PulseTuning
	expect_near(t.trail_deg, TRAIL_DEG)
	expect_near(t.trail_lag, TRAIL_LAG)
	expect_near(t.min_frequency, 0.12)
	expect_near(t.max_frequency, 0.4)
	expect_near(t.squeeze_share, 0.4)
	expect_near(t.min_amplitude, 0.35)
	expect(t.trail_splay_deg > 0.0, "splay is set")


func test_tentacles_never_cross_the_centre_line() -> void:
	var made: Array = _make()
	var root: Node3D = made[0] as Node3D
	var m: PulseModifier = made[1] as PulseModifier
	var sk: Skeleton3D = _skel(root)
	var t: PulseTuning = load(TUNING) as PulseTuning
	var hub: int = sk.find_bone("root")
	m.set_intensity(1.0)
	var chains: int = 8
	var inner: Dictionary = {}       ## bone name -> smallest signed distance along its rest direction
	var tips: Array[PackedVector2Array] = []
	for c: int in chains:
		tips.append(PackedVector2Array())
	var steps: int = 120
	for s: int in steps + 1:
		m.set_phase(TAU * float(s) / float(steps))
		m.pose()
		var origin: Vector3 = sk.get_bone_global_pose(hub).origin
		for n: String in t.trail_bones:
			var i: int = sk.find_bone(n)
			var rest: Vector3 = sk.get_bone_global_rest(i).origin - sk.get_bone_global_rest(hub).origin
			var p: Vector3 = sk.get_bone_global_pose(i).origin - origin
			var d: float = Vector2(p.x, p.z).dot(Vector2(rest.x, rest.z).normalized())
			if not inner.has(n) or d < (inner[n] as float):
				inner[n] = d
			if n.begins_with("tent") and n.ends_with("_%d" % (t.trail_chain_length - 1)):
				tips[int(n.substr(4, 1))].append(Vector2(p.x, p.z))
	var tentacle_min: float = 1000.0
	for n: String in inner:
		var d2: float = inner[n] as float
		if n.ends_with("_0"):
			continue   # the root bone does not swing
		expect(d2 > MIN_CLEARANCE, "%s stays on its own side of the centre line (%.3f)" % [n, d2])
		if n.begins_with("tent") and d2 < tentacle_min:
			tentacle_min = d2
	expect(tentacle_min < NEARLY_MEETING, "tentacles still nearly meet (innermost %.3f m)" % tentacle_min)
	# Opposite chains (180 degrees apart) never have crossing tip paths.
	for c: int in chains / 2:
		var a: PackedVector2Array = tips[c]
		var b: PackedVector2Array = tips[c + chains / 2]
		for u: int in a.size() - 1:
			for v: int in b.size() - 1:
				expect(Geometry2D.segment_intersects_segment(a[u], a[u + 1], b[v], b[v + 1]) == null, "tip paths of tent%d and tent%d cross" % [c, c + chains / 2])
	root.queue_free()
