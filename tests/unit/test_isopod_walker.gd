extends TestCase
## The giant isopod walk (CrabModifier with seven 3-bone leg slots per side, forward along Z, no claws or eyes): driven
## bones follow the gait at a given time and speed, per-instance phase, loud failure on a missing bone.

const SCENE: String = "res://src/creature/isopod_walker.tscn"
const TUNING: String = "res://src/creature/isopod_tuning.tres"


func _make() -> CrabWalker:
	var s: CrabWalker = (load(SCENE) as PackedScene).instantiate() as CrabWalker
	runner.add_child(s)
	return s


func _skel(s: CrabWalker) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _tip(s: CrabWalker, i: int) -> Vector3:
	var leg: Dictionary = s.modifier._legs[i]
	var pts: Array[Vector3] = leg["pts"] as Array[Vector3]
	var b: int = (leg["bones"] as Array[int])[2]
	var g: Transform3D = _skel(s).get_bone_global_pose(b)
	return g.origin + g.basis * (pts[3] - pts[2])


func _rest_tip(s: CrabWalker, i: int) -> Vector3:
	return (s.modifier._legs[i]["pts"] as Array[Vector3])[3]


func test_wrapper_finds_every_bone() -> void:
	var s: CrabWalker = _make()
	expect(s.modifier != null and s.modifier.ready_ok, "every bone found")
	expect_eq(s.modifier._legs.size(), 14)
	expect_eq(s.modifier._eyes.size(), 0)
	expect_eq(s.modifier._claws.size(), 0)
	expect(s.tuning.travel_forward, "walks along Z")
	s.free()


func test_rest_tips_on_floor() -> void:
	var s: CrabWalker = _make()
	for i: int in 14:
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
	for i: int in 14:
		var u: float = CrabModifier.leg_cycle(0.9, m._legs[i]["group"] as int)
		var f: Vector2 = CrabModifier.foot_offset(t, u, CrabModifier.RIGHT, gain, 0.7)
		var want: Vector3 = _rest_tip(s, i) + Vector3(0.0, f.y, f.x)
		expect((_tip(s, i) - want).length() < 0.001, "leg %d tip follows the gait formula" % i)
	s.free()


func test_two_groups_half_a_cycle_apart() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	m.set_speed(1.0)
	m.set_phase(TAU * 0.75)
	m.pose()
	var lifted: int = 0
	for i: int in 14:
		if _tip(s, i).y > 0.002:
			lifted += 1
			expect(m._legs[i]["group"] == 0, "the lifted legs are group 0")
	expect_eq(lifted, 7)
	s.free()


func test_speed_zero_only_idle_shifts() -> void:
	var s: CrabWalker = _make()
	var m: CrabModifier = s.modifier
	m.set_speed(0.0)
	for k: int in 10:
		m.advance(0.1)
		m.pose()
		for i: int in 14:
			expect((_tip(s, i) - _rest_tip(s, i)).length() < 0.001, "foot planted at rest")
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
	var seen: Dictionary = {}
	for k: int in 6:
		var c: CrabWalker = _make()
		seen[snappedf(c.modifier.get_phase(), 0.0001)] = true
		c.free()
	expect(seen.size() > 1, "random start phases")
	a.free()
	b.free()


func test_missing_bone_fails_loudly() -> void:
	var skel: Skeleton3D = Skeleton3D.new()
	skel.add_bone("body")
	runner.add_child(skel)
	var m: CrabModifier = CrabModifier.new()
	m.tuning = load(TUNING) as CrabTuning
	expect(not m.setup(skel), "setup returns false")
	expect(not m.ready_ok, "not ready")
	m.free()
	skel.queue_free()
