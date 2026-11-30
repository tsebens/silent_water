extends TestCase
## The hermit crab walk (CrabModifier with two leg slots per side): formulas, leg groups, idle, direction, raise, claw fingers, per-instance phase,
## stance feet on Y=0 against the rigged asset, and loud failure on a missing bone.

const SCENE: String = "res://src/creature/hermit_crab_walker.tscn"


func _make() -> CrabWalker:
	var s: CrabWalker = (load(SCENE) as PackedScene).instantiate() as CrabWalker
	runner.add_child(s)
	return s


func _skel(s: CrabWalker) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


## Foot tip of leg `i` in skeleton space, from the posed last bone and the rest shin.
func _tip(s: CrabWalker, i: int) -> Vector3:
	var leg: Dictionary = s.modifier._legs[i]
	var pts: Array[Vector3] = leg["pts"] as Array[Vector3]
	var b: int = (leg["bones"] as Array[int])[3]
	var g: Transform3D = _skel(s).get_bone_global_pose(b)
	return g.origin + g.basis * (pts[4] - pts[3])


func _rest_tip(s: CrabWalker, i: int) -> Vector3:
	return (s.modifier._legs[i]["pts"] as Array[Vector3])[4]


func _bone_pos(s: CrabWalker, bone: String) -> Vector3:
	return _skel(s).get_bone_global_pose(_skel(s).find_bone(bone)).origin


func test_wrapper_has_skeleton_and_active_behaviour() -> void:
	var s: CrabWalker = _make()
	expect(_skel(s) != null, "one Skeleton3D")
	expect(s.modifier != null and s.modifier.ready_ok, "every bone found")
	expect(s.modifier._legs.size() == 4, "four legs")
	expect(s.tuning != null, "default tuning set")
	s.free()


func test_default_tuning_resource_loads() -> void:
	var t: CrabTuning = load("res://src/creature/hermit_crab_tuning.tres") as CrabTuning
	expect(t != null, "tuning resource loads")


func test_rest_tips_on_floor() -> void:
	var s: CrabWalker = _make()
	for i: int in 4:
		expect_near(_rest_tip(s, i).y, 0.0, 0.0005, "rest tip %d on Y=0" % i)
	s.free()


func test_driven_bones_follow_formula() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	var t: CrabTuning = s.tuning
	m.set_speed(0.7)
	m.set_direction(CrabModifier.RIGHT)
	m.set_phase(0.9)
	m.pose()
	var gain: float = CrabModifier.gait_gain(t, 0.7)
	for i: int in 4:
		var u: float = CrabModifier.leg_cycle(0.9, m._legs[i]["group"] as int)
		var f: Vector2 = CrabModifier.foot_offset(t, u, CrabModifier.RIGHT, gain, 0.7)
		var want: Vector3 = _rest_tip(s, i) + Vector3(f.x, f.y, 0.0)
		expect((_tip(s, i) - want).length() < 0.0005, "leg %d tip follows the gait formula" % i)
	var off: Vector3 = CrabModifier.body_offset(t, 0.9, m.get_idle_phase(), gain)
	var c: Vector3 = _skel(s).get_bone_pose(_skel(s).find_bone("carapace")).origin - m._c0
	expect((c - off).length() < 0.0001, "carapace follows the bob formula")
	expect(absf(off.y) > 0.0, "the carapace bobs")
	s.free()


func test_leg_groups_half_a_cycle_apart() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	var skel: Skeleton3D = _skel(s)
	var group_of: Dictionary = {}
	for i: int in 4:
		group_of[(skel.get_bone_name((m._legs[i]["bones"] as Array[int])[0]))] = m._legs[i]["group"]
	for n: String in ["legL1_0", "legR0_0"]:
		expect(group_of[n] == group_of["legL1_0"], "%s walks with left 2" % n)
	for n: String in ["legL0_0", "legR1_0"]:
		expect(group_of[n] != group_of["legL1_0"], "%s walks against left 2" % n)
	for p: float in [0.0, 0.3, 1.1, 4.0]:
		var d: float = fposmod(CrabModifier.leg_cycle(p, 1) - CrabModifier.leg_cycle(p, 0), 1.0)
		expect_near(d, 0.5, 1e-6, "groups half a cycle apart at %f" % p)
	# mid-swing of group 0: its four tips are lifted and the other four planted
	m.set_speed(1.0)
	m.set_phase(TAU * 0.75)
	m.pose()
	var lifted: int = 0
	var planted: int = 0
	for i: int in 4:
		var y: float = _tip(s, i).y
		if y > 0.0025:
			lifted += 1
			expect(m._legs[i]["group"] == 0, "the lifted legs are group 0")
		elif absf(y) < 0.001:
			planted += 1
	expect(lifted == 2 and planted == 2, "two lifted, two planted (%d, %d)" % [lifted, planted])
	s.free()


func test_stance_tips_stay_on_floor_over_a_cycle() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	for sp: float in [0.3, 1.0]:
		for dir: int in [CrabModifier.RIGHT, CrabModifier.LEFT]:
			m.set_speed(sp)
			m.set_direction(dir)
			var worst: float = 0.0
			for k: int in 64:
				m.set_phase(TAU * float(k) / 64.0)
				m.pose()
				for i: int in 4:
					var u: float = CrabModifier.leg_cycle(m.get_phase(), m._legs[i]["group"] as int)
					if u < 0.5:
						worst = maxf(worst, absf(_tip(s, i).y))
			expect(worst < 0.001, "stance tip within 1 mm of Y=0 at speed %.1f (worst %.4f m)" % [sp, worst])
	s.free()


func test_speed_zero_only_idle_shifts() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	m.set_speed(0.0)
	var f0: float = m.get_phase()
	for k: int in 40:
		m.advance(0.1)
		m.pose()
		for i: int in 4:
			expect((_tip(s, i) - _rest_tip(s, i)).length() < 0.0005, "foot planted at rest")
	expect_near(m.get_phase(), f0, 1e-6, "the gait clock does not run at speed 0")
	var off: Vector3 = CrabModifier.body_offset(s.tuning, m.get_phase(), m.get_idle_phase(), 0.0)
	expect_near(off.y, 0.0, 1e-9, "no bob at rest")
	expect(CrabModifier.body_offset(s.tuning, 0.0, PI / 2.0, 0.0).x > 0.0, "idle sway shifts the carapace")
	s.free()


func test_direction_flips_swing() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	m.set_speed(1.0)
	m.set_phase(TAU * 0.1)
	m.set_direction(CrabModifier.RIGHT)
	m.pose()
	var right: Array[float] = []
	for i: int in 4:
		right.append(_tip(s, i).x - _rest_tip(s, i).x)
	m.set_direction(CrabModifier.LEFT)
	m.pose()
	for i: int in 4:
		var l: float = _tip(s, i).x - _rest_tip(s, i).x
		expect(absf(l + right[i]) < 0.001 and absf(l) > 0.0015, "leg %d swings the other way" % i)
	s.free()


func test_raise_lifts_both_claws() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	m.pose()
	var before: Array[float] = [_bone_pos(s, "clawR_finger").y, _bone_pos(s, "clawL_finger").y]
	var arm: Array[float] = [_bone_pos(s, "clawR_palm").y, _bone_pos(s, "clawL_palm").y]
	m.raise()
	expect(m.is_raised(), "raised")
	m.advance(s.tuning.raise_rise_time + 0.1)
	m.pose()
	expect(_bone_pos(s, "clawR_finger").y > before[0] + 0.004, "right claw lifts")
	expect(_bone_pos(s, "clawL_finger").y > before[1] + 0.003, "left claw lifts")
	expect(_bone_pos(s, "clawR_palm").y > arm[0] + 0.002 and _bone_pos(s, "clawL_palm").y > arm[1] + 0.001, "both palms lift")
	m.advance(s.tuning.raise_hold_time + s.tuning.raise_fall_time + 0.1)
	m.pose()
	expect(not m.is_raised(), "lowered again")
	expect(absf(_bone_pos(s, "clawR_palm").y - arm[0]) < 0.001, "the claw is back down")
	s.free()


func test_claw_fingers_out_of_step() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	m.set_finger_phase(0, 0.0)
	m.set_finger_phase(1, 0.0)
	m.advance(8.0)
	var a: float = CrabModifier.finger_angle(s.tuning, m.get_finger_phase(0), 0.0)
	var b: float = CrabModifier.finger_angle(s.tuning, m.get_finger_phase(1), 0.0)
	expect(absf(a - b) > deg_to_rad(2.0), "fingers at different openings from the same start")
	m.pose()
	var skel: Skeleton3D = _skel(s)
	var qa: Quaternion = skel.get_bone_pose_rotation(skel.find_bone("clawR_finger"))
	var qb: Quaternion = skel.get_bone_pose_rotation(skel.find_bone("clawL_finger"))
	expect_near(absf(qa.get_euler().y), a, 0.001, "right finger follows its formula")
	expect_near(absf(qb.get_euler().y), b, 0.001, "left finger follows its formula")
	expect(qa.get_euler().y * qb.get_euler().y < 0.0, "the fingers open in mirror directions")
	expect(s.tuning.finger_frequency[0] != s.tuning.finger_frequency[1], "different rates")
	s.free()


func test_eye_stalks_twitch_now_and_then() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	var skel: Skeleton3D = _skel(s)
	m.pose()
	expect(skel.get_bone_pose_rotation(skel.find_bone("eyeR")).is_equal_approx(Quaternion.IDENTITY), "still at first")
	m.twitch_eye(0)
	m.advance(s.tuning.twitch_time * 0.5)
	m.pose()
	expect(not skel.get_bone_pose_rotation(skel.find_bone("eyeR")).is_equal_approx(Quaternion.IDENTITY), "right eye twitches")
	var twitched: bool = false
	for k: int in 400:
		m.advance(0.05)
		if m._twitch_t[1] >= 0.0:
			twitched = true
	expect(twitched, "the left eye twitches on its own within 20 s")
	s.free()


func test_two_instances_differ_in_phase() -> void:
	var a: CrabWalker = _make()
	var b: CrabWalker = _make()
	# Start phases are random; pin them apart so a close draw cannot flake the pose check.
	a.modifier.set_phase(0.3)
	b.modifier.set_phase(2.4)
	a.modifier.set_speed(1.0)
	b.modifier.set_speed(1.0)
	a.modifier.pose()
	b.modifier.pose()
	expect((_tip(a, 0) - _tip(b, 0)).length() > 0.0003, "poses differ")
	a.free()
	b.free()


func test_missing_bone_fails_loudly() -> void:
	var skel: Skeleton3D = Skeleton3D.new()
	skel.add_bone("carapace")
	runner.add_child(skel)
	var m: CrabModifier = CrabModifier.new()
	m.tuning = CrabTuning.new()
	expect(not m.setup(skel), "setup returns false")
	expect(not m.ready_ok, "not ready")
	m.free()
	skel.queue_free()


func test_no_colour_literals() -> void:
	for p: String in ["crab_modifier.gd", "crab_walker.gd", "crab_tuning.gd"]:
		var src: String = FileAccess.get_file_as_string("res://src/creature/" + p)
		expect(not src.contains("Color("), "%s has no colour literal" % p)


func test_tuning_is_two_slots_at_ten_centimetres() -> void:
	var t: CrabTuning = load("res://src/creature/hermit_crab_tuning.tres") as CrabTuning
	expect_eq(t.leg_slots, 2)
	expect(t.stride < 0.02 and t.lift < 0.008, "stride and lift scaled to 10 cm")
	var c: CrabTuning = load("res://src/creature/crab_tuning.tres") as CrabTuning
	expect(t.idle_frequency < c.idle_frequency, "slower idle than the crab")
