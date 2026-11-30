extends TestCase
## The sea turtle swim behaviour: bones follow the motion, per-instance phase, loud failure on a missing bone.

const SCENE: String = "res://src/creature/sea_turtle_swimmer.tscn"


func _make() -> SeaTurtleSwimmer:
	var s: SeaTurtleSwimmer = (load(SCENE) as PackedScene).instantiate() as SeaTurtleSwimmer
	runner.add_child(s)
	return s


func _skel(s: SeaTurtleSwimmer) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _angle(skel: Skeleton3D, bone: String, axis: Vector3) -> float:
	var i: int = skel.find_bone(bone)
	var q: Quaternion = skel.get_bone_rest(i).basis.get_rotation_quaternion().inverse() * skel.get_bone_pose_rotation(i)
	return q.get_euler(EULER_ORDER_YXZ).dot(axis)


func test_has_skeleton_and_modifier() -> void:
	var s: SeaTurtleSwimmer = _make()
	expect(s.modifier != null, "modifier created")
	if s.modifier != null:
		expect(s.modifier.ready_ok, "every bone found")
		expect(s.modifier.get_parent() == _skel(s), "modifier under the skeleton")
	s.free()


func test_driven_bones_follow_the_motion() -> void:
	var s: SeaTurtleSwimmer = _make()
	var t: SeaTurtleTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	s.set_speed(0.7)
	s.set_turn(0.4)
	s.modifier.set_phase(1.1)
	s.modifier.pose()
	for k: int in 2:
		var l: float = SeaTurtleModifier.front_stroke(t, k, 1.1, 0.7, 0.4, 1.0)
		var r: float = SeaTurtleModifier.front_stroke(t, k, 1.1, 0.7, 0.4, -1.0)
		expect(absf(_angle(skel, "front_l%d" % k, Vector3.BACK) - l) < 0.001, "front_l%d follows the stroke" % k)
		expect(absf(_angle(skel, "front_r%d" % k, Vector3.BACK) - r) < 0.001, "front_r%d follows the stroke" % k)
	expect(absf(_angle(skel, "rear_l", Vector3.RIGHT) - SeaTurtleModifier.rear_angle(t, 1.1, 0.7, 0.4, 1.0)) < 0.001, "rear_l follows")
	var shell: int = skel.find_bone("shell")
	var dy: float = skel.get_bone_pose_position(shell).y - skel.get_bone_rest(shell).origin.y
	expect(absf(dy - SeaTurtleModifier.bob(t, 1.1, 0.7)) < 0.0001, "shell bobs")
	var before: Quaternion = skel.get_bone_pose_rotation(skel.find_bone("front_l0"))
	s.modifier.advance(0.5)
	s.modifier.pose()
	expect(skel.get_bone_pose_rotation(skel.find_bone("front_l0")) != before, "flipper moves with time")
	s.free()


func test_flippers_stroke_in_unison_and_turn_steers() -> void:
	var t: SeaTurtleTuning = SeaTurtleTuning.new()
	expect_near(SeaTurtleModifier.front_stroke(t, 0, 0.9, 1.0, 0.0, 1.0), -SeaTurtleModifier.front_stroke(t, 0, 0.9, 1.0, 0.0, -1.0))
	expect(SeaTurtleModifier.rear_angle(t, 0.0, 1.0, 1.0, 1.0) > SeaTurtleModifier.rear_angle(t, 0.0, 1.0, 1.0, -1.0), "turning left drags the left rear flipper")
	expect(SeaTurtleModifier.frequency(t, 1.0) > SeaTurtleModifier.frequency(t, 0.0), "speed raises the stroke rate")


func test_two_instances_differ_in_phase() -> void:
	var a: SeaTurtleSwimmer = _make()
	var b: SeaTurtleSwimmer = _make()
	expect(not is_equal_approx(a.modifier.get_phase(), b.modifier.get_phase()), "start phases differ")
	a.set_speed(1.0)
	b.set_speed(1.0)
	a.modifier.pose()
	b.modifier.pose()
	var qa: Quaternion = _skel(a).get_bone_pose_rotation(_skel(a).find_bone("front_l0"))
	var qb: Quaternion = _skel(b).get_bone_pose_rotation(_skel(b).find_bone("front_l0"))
	expect(not qa.is_equal_approx(qb), "poses differ")
	a.free()
	b.free()


func test_missing_bone_fails_loudly() -> void:
	var skel: Skeleton3D = Skeleton3D.new()
	skel.add_bone("shell")
	runner.add_child(skel)
	var m: SeaTurtleModifier = SeaTurtleModifier.new()
	m.tuning = load("res://src/creature/sea_turtle_tuning.tres") as SeaTurtleTuning
	expect(not m.setup(skel), "setup returns false")
	expect(not m.ready_ok, "not ready")
	m.free()
	skel.queue_free()
