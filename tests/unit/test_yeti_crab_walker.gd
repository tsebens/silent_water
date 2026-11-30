extends TestCase
## The yeti crab walk (CrabModifier with three leg slots per side and no eyes): driven bones follow the gait at a given time and
## speed, per-instance phase, loud failure on a missing named bone, and a tuning with no eyes accepted.

const SCENE: String = "res://src/creature/yeti_crab_walker.tscn"
const TUNING: String = "res://src/creature/yeti_crab_tuning.tres"


func _make() -> CrabWalker:
	var s: CrabWalker = (load(SCENE) as PackedScene).instantiate() as CrabWalker
	runner.add_child(s)
	return s


func _skel(s: CrabWalker) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _tip(s: CrabWalker, i: int) -> Vector3:
	var leg: Dictionary = s.modifier._legs[i]
	var pts: Array[Vector3] = leg["pts"] as Array[Vector3]
	var b: int = (leg["bones"] as Array[int])[3]
	var g: Transform3D = _skel(s).get_bone_global_pose(b)
	return g.origin + g.basis * (pts[4] - pts[3])


func _rest_tip(s: CrabWalker, i: int) -> Vector3:
	return (s.modifier._legs[i]["pts"] as Array[Vector3])[4]


func test_wrapper_uses_the_yeti_tuning_and_finds_every_bone() -> void:
	var s: CrabWalker = _make()
	expect(s.modifier != null and s.modifier.ready_ok, "every bone found")
	expect_eq(s.modifier._legs.size(), 6)
	expect_eq(s.modifier._eyes.size(), 0)
	expect_eq(s.tuning.leg_slots, 3)
	expect_eq(s.tuning.eye_sides.size(), 0)
	s.free()


func test_tuning_is_scaled_to_fifteen_centimetres() -> void:
	var t: CrabTuning = load(TUNING) as CrabTuning
	var c: CrabTuning = load("res://src/creature/crab_tuning.tres") as CrabTuning
	expect(t.stride < c.stride and t.lift < c.lift, "smaller than the crab's")
	expect(t.stride > 0.011 and t.lift > 0.0045, "larger than the hermit crab's")
	expect(t.idle_frequency < c.idle_frequency, "slower idle than the crab")


func test_rest_tips_on_floor() -> void:
	var s: CrabWalker = _make()
	for i: int in 6:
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
	for i: int in 6:
		var u: float = CrabModifier.leg_cycle(0.9, m._legs[i]["group"] as int)
		var f: Vector2 = CrabModifier.foot_offset(t, u, CrabModifier.RIGHT, gain, 0.7)
		var want: Vector3 = _rest_tip(s, i) + Vector3(f.x, f.y, 0.0)
		expect((_tip(s, i) - want).length() < 0.0005, "leg %d tip follows the gait formula" % i)
	var off: Vector3 = CrabModifier.body_offset(t, 0.9, m.get_idle_phase(), gain)
	var c: Vector3 = _skel(s).get_bone_pose(_skel(s).find_bone("carapace")).origin - m._c0
	expect((c - off).length() < 0.0001, "carapace follows the bob formula")
	s.free()


func test_two_groups_half_a_cycle_apart() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	var groups: Array[int] = [0, 0]
	for i: int in 6:
		groups[m._legs[i]["group"] as int] += 1
	expect(groups[0] == 3 and groups[1] == 3, "three legs in each group")
	m.set_speed(1.0)
	m.set_phase(TAU * 0.75)
	m.pose()
	var lifted: int = 0
	for i: int in 6:
		if _tip(s, i).y > 0.002:
			lifted += 1
			expect(m._legs[i]["group"] == 0, "the lifted legs are group 0")
	expect_eq(lifted, 3)
	s.free()


func test_speed_zero_only_idle_shifts() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	m.set_speed(0.0)
	for k: int in 20:
		m.advance(0.1)
		m.pose()
		for i: int in 6:
			expect((_tip(s, i) - _rest_tip(s, i)).length() < 0.0005, "foot planted at rest")
	s.free()


func test_two_instances_differ_in_phase() -> void:
	var a: CrabWalker = _make()
	var b: CrabWalker = _make()
	a.modifier.set_phase(0.3)
	b.modifier.set_phase(2.4)
	a.modifier.set_speed(1.0)
	b.modifier.set_speed(1.0)
	a.modifier.pose()
	b.modifier.pose()
	expect((_tip(a, 0) - _tip(b, 0)).length() > 0.0003, "poses differ")
	# Unpinned instances draw their own phase.
	var seen: Dictionary = {}
	for k: int in 6:
		var c: CrabWalker = _make()
		seen[snappedf(c.modifier.get_phase(), 0.0001)] = true
		c.free()
	expect(seen.size() > 1, "random start phases")
	a.free()
	b.free()


func test_missing_named_bone_fails_loudly() -> void:
	var skel: Skeleton3D = Skeleton3D.new()
	skel.add_bone("carapace")
	runner.add_child(skel)
	var m: CrabModifier = CrabModifier.new()
	m.tuning = load(TUNING) as CrabTuning
	expect(not m.setup(skel), "setup returns false")
	expect(not m.ready_ok, "not ready")
	m.free()
	skel.queue_free()


func test_tuning_naming_eyes_needs_eye_bones() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = CrabModifier.new()
	m.tuning = (load(TUNING) as CrabTuning).duplicate() as CrabTuning
	m.tuning.eye_sides = PackedStringArray(["R", "L"])
	expect(not m.setup(_skel(s)), "the yeti crab has no eyeR, so a tuning that names it fails")
	m.free()
	s.free()


func test_no_eyes_is_accepted() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	m.advance(30.0)
	m.pose()
	expect(m.ready_ok, "still ready after a long run")
	s.free()
