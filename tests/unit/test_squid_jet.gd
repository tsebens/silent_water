extends TestCase
## The squid jet behaviour: bones follow the motion, per-instance phase, loud failure on a missing bone.

const SCENE: String = "res://src/creature/squid_swimmer.tscn"


func _make() -> SquidSwimmer:
	var s: SquidSwimmer = (load(SCENE) as PackedScene).instantiate() as SquidSwimmer
	runner.add_child(s)
	return s


func _skel(s: SquidSwimmer) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _angle(skel: Skeleton3D, bone: String, axis: Vector3) -> float:
	var i: int = skel.find_bone(bone)
	var q: Quaternion = skel.get_bone_rest(i).basis.get_rotation_quaternion().inverse() * skel.get_bone_pose_rotation(i)
	return q.get_euler(EULER_ORDER_YXZ).dot(axis)


func test_has_skeleton_and_modifier() -> void:
	var s: SquidSwimmer = _make()
	expect(s.modifier != null, "modifier created")
	if s.modifier != null:
		expect(s.modifier.ready_ok, "every bone found")
		expect(s.modifier.get_parent() == _skel(s), "modifier under the skeleton")
	s.free()


func test_driven_bones_follow_the_motion() -> void:
	var s: SquidSwimmer = _make()
	var t: SquidJetTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	s.set_speed(0.7)
	s.set_turn(0.4)
	s.modifier.set_phase(1.3)
	s.modifier.pose()
	expect(absf(_angle(skel, "fin_l", Vector3.BACK) - SquidJet.fin_angle(t, 1.3, 0.7, 0.4, 1.0)) < 0.001, "fin_l ripples")
	expect(absf(_angle(skel, "fin_r", Vector3.BACK) - SquidJet.fin_angle(t, 1.3, 0.7, 0.4, -1.0)) < 0.001, "fin_r ripples")
	expect(absf(_angle(skel, "arm_3_1", Vector3.RIGHT) - SquidJet.trail_angle(t, 1, 1.3, 0.7)) < 0.001, "arm streams")
	expect(absf(_angle(skel, "tentacle_r_2", Vector3.RIGHT) - SquidJet.trail_angle(t, 2, 1.3, 0.7)) < 0.001, "tentacle streams")
	expect(absf(_angle(skel, "head", Vector3.UP) - SquidJet.head_yaw(t, 0.4)) < 0.001, "head yaws into the turn")
	expect_near(skel.get_bone_pose_scale(skel.find_bone("mantle")).x, SquidJet.mantle_scale(t, 1.3, 0.7))
	var m: int = skel.find_bone("mantle")
	var dz: float = skel.get_bone_pose_position(m).z - skel.get_bone_rest(m).origin.z
	expect(absf(dz - SquidJet.surge(t, 1.3, 0.7)) < 0.0001, "mantle surges")
	var before: Quaternion = skel.get_bone_pose_rotation(skel.find_bone("arm_0_1"))
	s.modifier.advance(0.3)
	s.modifier.pose()
	expect(skel.get_bone_pose_rotation(skel.find_bone("arm_0_1")) != before, "arms move with time")
	s.free()


func test_rhythm_and_speed() -> void:
	var t: SquidJetTuning = SquidJetTuning.new()
	expect(SquidJet.frequency(t, 1.0) > SquidJet.frequency(t, 0.0), "speed raises the jet rate")
	expect(SquidJet.mantle_scale(t, 0.0, 1.0) > SquidJet.mantle_scale(t, TAU * t.squeeze_share, 1.0), "squeeze narrows the mantle")
	expect_near(SquidJet.fin_angle(t, 0.4, 1.0, 0.0, 1.0), -SquidJet.fin_angle(t, 0.4, 1.0, 0.0, -1.0))


func test_two_instances_differ_in_phase() -> void:
	var a: SquidSwimmer = _make()
	var b: SquidSwimmer = _make()
	expect(not is_equal_approx(a.modifier.get_phase(), b.modifier.get_phase()), "start phases differ")
	a.set_speed(1.0)
	b.set_speed(1.0)
	a.modifier.pose()
	b.modifier.pose()
	var qa: Quaternion = _skel(a).get_bone_pose_rotation(_skel(a).find_bone("fin_l"))
	var qb: Quaternion = _skel(b).get_bone_pose_rotation(_skel(b).find_bone("fin_l"))
	expect(not qa.is_equal_approx(qb), "poses differ")
	a.free()
	b.free()


func test_missing_bone_fails_loudly() -> void:
	var skel: Skeleton3D = Skeleton3D.new()
	skel.add_bone("mantle")
	runner.add_child(skel)
	var m: SquidJet = SquidJet.new()
	m.tuning = load("res://src/creature/squid_jet_tuning.tres") as SquidJetTuning
	expect(not m.setup(skel), "setup returns false")
	expect(not m.ready_ok, "not ready")
	m.free()
	skel.queue_free()
