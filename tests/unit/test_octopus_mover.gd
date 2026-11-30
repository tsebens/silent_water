extends TestCase
## The octopus mover: formulas, per-instance and per-arm phase, breathing, crawl, arms on or above Y=0 over time, loud
## failure on a missing bone, and that no game path references it.

const SCENE: String = "res://assets/models/organics/octopus/octopus.tscn"


func _make() -> Array:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var m: OctopusMover = OctopusMover.attach(root, load("res://src/creature/octopus_tuning.tres") as OctopusTuning)
	return [root, m]


func _arm_skel(root: Node3D, k: int) -> Skeleton3D:
	return root.get_node("Arm%d" % k).find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


## Local pose rotation of bone `bone` of arm `k`.
func _q(root: Node3D, k: int, bone: String) -> Quaternion:
	var s: Skeleton3D = _arm_skel(root, k)
	return s.get_bone_pose_rotation(s.find_bone(bone))


func _body_skel(root: Node3D) -> Skeleton3D:
	return root.get_node("Body").find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_attach_finds_every_bone() -> void:
	var a: Array = _make()
	var m: OctopusMover = a[1]
	expect(m != null and m.ready_ok, "every bone found")
	expect(m._arms.size() == 8, "eight arms")
	expect(m._mantle.size() == 2, "two mantle bones")
	(a[0] as Node).free()


func test_default_tuning_resource_loads() -> void:
	var t: OctopusTuning = load("res://src/creature/octopus_tuning.tres") as OctopusTuning
	expect(t != null, "tuning resource loads")


func test_driven_bones_follow_formula() -> void:
	var a: Array = _make()
	var root: Node3D = a[0]
	var m: OctopusMover = a[1]
	var t: OctopusTuning = m.tuning
	m.set_phase(0.7)
	m.set_breath_phase(1.9)
	m.set_crawl_phase(2.2)
	m.set_crawl(0.6)
	m.pose()
	for k: int in 8:
		var lead: float = m._arms[k]["lead"] as float
		var ph: float = OctopusMover.arm_phase(t, k, 0.7)
		for j: int in 6:
			var want: float = OctopusMover.curl_angle(t, j, ph, 0.6, lead) + OctopusMover.reach_angle(t, j, k, 2.2, 0.6, lead)
			var q: Quaternion = _q(root, k, "arm_%d" % j)
			if j > 0:
				expect_near(q.get_angle(), want, 0.0001, "arm %d bone %d curl" % [k, j])
	var sk: Skeleton3D = _body_skel(root)
	for i: int in 2:
		expect_near(sk.get_bone_pose_scale(sk.find_bone("mantle_%d" % i)).x, OctopusMover.breath_scale(t, i, 1.9), 0.00001, "mantle %d swell" % i)
	var off: Vector3 = sk.get_bone_pose_position(sk.find_bone("body")) - sk.get_bone_rest(sk.find_bone("body")).origin
	expect((off - OctopusMover.body_offset(t, 2.2, 0.6)).length() < 0.00001, "body offset follows the formula")
	root.free()


func test_tips_curl_most_and_waves_travel_root_to_tip() -> void:
	var t: OctopusTuning = OctopusTuning.new()
	expect(t.curl_deg[5] > t.curl_deg[0], "tip curls more than root")
	var peak0: float = 0.0
	var peak5: float = 0.0
	var at0: float = 0.0
	var at5: float = 0.0
	for i: int in 360:
		var ph: float = TAU * float(i) / 360.0
		var c0: float = OctopusMover.curl_angle(t, 3, ph, 0.0, 0.0)
		var c5: float = OctopusMover.curl_angle(t, 5, ph, 0.0, 0.0)
		if c0 > peak0:
			peak0 = c0
			at0 = ph
		if c5 > peak5:
			peak5 = c5
			at5 = ph
	expect(peak5 > peak0, "tip curls more than the middle")
	expect(fposmod(at5 - at0, TAU) > 0.0 and fposmod(at5 - at0, TAU) < PI or fposmod(at5 - at0, TAU) > PI, "the tip peaks at another moment")
	# the wave reaches the tip after the root: bone j peaks when sin(phase - lag*j) peaks, i.e. later in phase
	expect_near(fposmod(at5 - at0, TAU), fposmod(TAU * t.wave_lag * 2.0, TAU), 0.03, "tip lags by two bones' lag")


func test_arms_differ_in_phase_and_pose() -> void:
	var a: Array = _make()
	var root: Node3D = a[0]
	var m: OctopusMover = a[1]
	m.set_phase(0.5)
	m.pose()
	var seen: Dictionary = {}
	for k: int in 8:
		expect(absf(fposmod(OctopusMover.arm_phase(m.tuning, k, 0.5) - OctopusMover.arm_phase(m.tuning, 0, 0.5), TAU)) > 0.0 or k == 0, "arm %d own phase" % k)
		seen[snappedf(_q(root, k, "arm_5").get_angle(), 0.0001)] = true
	expect(seen.size() > 4, "arms hold different curls (%d distinct)" % seen.size())
	root.free()


func test_instances_start_at_random_phases() -> void:
	var a: Array = _make()
	var b: Array = _make()
	expect(absf((a[1] as OctopusMover).get_phase() - (b[1] as OctopusMover).get_phase()) > 0.0, "arm clocks differ")
	expect(absf((a[1] as OctopusMover).get_breath_phase() - (b[1] as OctopusMover).get_breath_phase()) > 0.0, "breath clocks differ")
	(a[1] as OctopusMover).set_phase(0.3)
	(b[1] as OctopusMover).set_phase(2.9)
	(a[1] as OctopusMover).pose()
	(b[1] as OctopusMover).pose()
	expect(absf(_q(a[0], 0, "arm_5").get_angle() - _q(b[0], 0, "arm_5").get_angle()) > 0.001, "poses differ")
	(a[0] as Node).free()
	(b[0] as Node).free()


func test_breathing_swells_and_settles() -> void:
	var a: Array = _make()
	var m: OctopusMover = a[1]
	var lo: float = 10.0
	var hi: float = 0.0
	for i: int in 100:
		m.advance(0.1)
		m.pose()
		var sk: Skeleton3D = _body_skel(a[0])
		var s: float = sk.get_bone_pose_scale(sk.find_bone("mantle_0")).x
		lo = minf(lo, s)
		hi = maxf(hi, s)
	expect(hi > 1.02 and lo < 0.98, "the mantle swells and settles (%.3f..%.3f)" % [lo, hi])
	(a[0] as Node).free()


func test_crawl_moves_leading_arms_and_body() -> void:
	var a: Array = _make()
	var root: Node3D = a[0]
	var m: OctopusMover = a[1]
	m.set_phase(1.0)
	m.set_crawl_phase(PI * 0.5 + m.tuning.pull_lag)   # body pull at its peak
	var before: Dictionary = {}
	m.set_crawl(0.0)
	m.pose()
	var sk: Skeleton3D = _body_skel(root)
	var body_i: int = sk.find_bone("body")
	var body0: Vector3 = sk.get_bone_pose_position(body_i)
	for k: int in 8:
		before[k] = _q(root, k, "arm_0")
	m.set_crawl(1.0)
	m.pose()
	var moved_lead: int = 0
	var moved_trail: int = 0
	for k: int in 8:
		var changed: bool = _q(root, k, "arm_0").angle_to(before[k] as Quaternion) > 0.001 \
			or absf(_q(root, k, "arm_3").get_angle() - OctopusMover.curl_angle(m.tuning, 3, OctopusMover.arm_phase(m.tuning, k, 1.0), 0.0, 0.0)) > 0.001
		if (m._arms[k]["lead"] as float) > 0.0:
			if changed:
				moved_lead += 1
		elif changed:
			moved_trail += 1
	expect(moved_lead >= 2, "leading arms change with crawl (%d)" % moved_lead)
	expect(moved_trail == 0, "arms to the side and behind do not (%d)" % moved_trail)
	expect(sk.get_bone_pose_position(body_i).z - body0.z > 0.005, "the body is pulled forward")
	root.free()


func test_crawl_zero_leaves_body_still() -> void:
	var t: OctopusTuning = OctopusTuning.new()
	for p: float in [0.0, 1.0, 2.5, 5.0]:
		expect(OctopusMover.body_offset(t, p, 0.0).length() < 1e-9, "no body offset at crawl 0")
		expect_near(OctopusMover.reach_angle(t, 3, 0, p, 0.0, 1.0), 0.0, 1e-9, "no reach at crawl 0")


func test_leading_arms_face_forward() -> void:
	var a: Array = _make()
	var m: OctopusMover = a[1]
	var leads: int = 0
	for arm: Dictionary in m._arms:
		if (arm["lead"] as float) > 0.0:
			leads += 1
	expect(leads >= 2 and leads <= 4, "a few arms lead (%d)" % leads)
	(a[0] as Node).free()


func test_arm_bones_stay_on_or_above_floor() -> void:
	var a: Array = _make()
	var root: Node3D = a[0]
	var m: OctopusMover = a[1]
	var worst: float = 1.0
	for c: float in [0.0, 0.5, 1.0]:
		m.set_crawl(c)
		for i: int in 200:
			m.advance(0.1)
			m.pose()
			for k: int in 8:
				var s: Skeleton3D = _arm_skel(root, k)
				for j: int in 6:
					# the arm instance only turns about Y and sits on the floor, so skeleton-space Y is world Y
					worst = minf(worst, s.get_bone_global_pose(j).origin.y)
	expect(worst >= 0.0, "arm bones stay on or above Y=0 (lowest %.5f)" % worst)
	root.free()


func test_missing_bone_fails_loudly() -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var t: OctopusTuning = OctopusTuning.new()
	t.arm_bone_prefix = "nope_"
	var m: OctopusMover = OctopusMover.new()
	m.tuning = t
	expect(not m.setup(root), "setup returns false")
	expect(not m.ready_ok, "not ready")
	m.pose()
	m.free()
	var t2: OctopusTuning = OctopusTuning.new()
	t2.arm_node_prefix = "Tentacle"
	var m2: OctopusMover = OctopusMover.new()
	m2.tuning = t2
	expect(not m2.setup(root), "a missing arm node fails too")
	m2.free()
	root.free()


func test_no_colour_literals_and_no_game_references() -> void:
	for p: String in ["octopus_mover.gd", "octopus_tuning.gd"]:
		var src: String = FileAccess.get_file_as_string("res://src/creature/" + p)
		expect(not src.contains("Color("), "%s has no colour literals" % p)
	var out: PackedStringArray = PackedStringArray()
	for dir: String in ["res://src/game", "res://src/session", "res://src/net"]:
		if DirAccess.dir_exists_absolute(dir):
			for f: String in DirAccess.get_files_at(dir):
				if f.ends_with(".gd") and FileAccess.get_file_as_string(dir + "/" + f).contains("OctopusMover"):
					out.append(f)
	expect(out.is_empty(), "game and session code do not reference it")
