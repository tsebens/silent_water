extends TestCase
## The lanternfish swim behaviour: bones follow the motion, per-instance phase, loud failure on a missing bone.

const SCENE: String = "res://src/creature/lanternfish_swimmer.tscn"


func _make() -> LanternfishSwimmer:
	var s: LanternfishSwimmer = (load(SCENE) as PackedScene).instantiate() as LanternfishSwimmer
	runner.add_child(s)
	return s


func _skel(s: LanternfishSwimmer) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _yaw_of(skel: Skeleton3D, bone: String) -> float:
	var i: int = skel.find_bone(bone)
	var q: Quaternion = skel.get_bone_rest(i).basis.get_rotation_quaternion().inverse() * skel.get_bone_pose_rotation(i)
	return q.get_euler(EULER_ORDER_YXZ).y


func test_has_skeleton_and_modifier() -> void:
	var s: LanternfishSwimmer = _make()
	expect(s.modifier != null, "modifier created")
	if s.modifier != null:
		expect(s.modifier.ready_ok, "every bone found")
		expect(s.modifier.get_parent() == _skel(s), "modifier under the skeleton")
	s.free()


func test_tuning_is_quick_gentle_and_short_stride() -> void:
	var t: SwimTuning = load("res://src/creature/lanternfish_swim_tuning.tres") as SwimTuning
	var sh: SwimTuning = load("res://src/creature/shark_swim_tuning.tres") as SwimTuning
	var h: SwimTuning = load("res://src/creature/herring_swim_tuning.tres") as SwimTuning
	expect(t != null, "tuning loads")
	expect(t.swim_frequency > h.swim_frequency, "quicker than the herring")
	expect(t.stride < h.stride, "shorter stride than the herring")
	expect(t.pectoral_frequency > sh.pectoral_frequency, "livelier fins than the shark")
	expect(t.pelvic_bones.is_empty(), "no pelvic bones on this rig")
	expect(t.body_length < 0.15, "a small fish")
	expect(t.max_yaw_deg < sh.max_yaw_deg, "gentler than the shark")


func test_driven_bones_follow_the_motion() -> void:
	var s: LanternfishSwimmer = _make()
	var t: SwimTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	s.set_speed(0.7)
	s.set_turn(0.4)
	s.modifier.set_phase(1.1)
	s.modifier.pose()
	var names: Array[String] = []
	for n: String in t.spine_bones:
		names.append(n)
	names.append(String(t.tail_bone))
	for k: int in names.size():
		var want: float = SwimWave.body_yaw(t, k, 1.1, 0.7, 0.4)
		expect(absf(_yaw_of(skel, names[k]) - want) < 0.001, "%s follows the wave" % names[k])
	var before: Quaternion = skel.get_bone_pose_rotation(skel.find_bone("tail"))
	s.modifier.advance(0.5)
	s.modifier.pose()
	expect(skel.get_bone_pose_rotation(skel.find_bone("tail")) != before, "tail moves with time")
	s.free()


func test_two_instances_differ_in_phase() -> void:
	var a: LanternfishSwimmer = _make()
	var b: LanternfishSwimmer = _make()
	expect(not is_equal_approx(a.modifier.get_phase(), b.modifier.get_phase()), "start phases differ")
	a.set_speed(1.0)
	b.set_speed(1.0)
	a.modifier.pose()
	b.modifier.pose()
	var qa: Quaternion = _skel(a).get_bone_pose_rotation(_skel(a).find_bone("tail"))
	var qb: Quaternion = _skel(b).get_bone_pose_rotation(_skel(b).find_bone("tail"))
	expect(not qa.is_equal_approx(qb), "poses differ")
	a.free()
	b.free()


func test_missing_bone_fails_loudly() -> void:
	var skel: Skeleton3D = Skeleton3D.new()
	skel.add_bone("spine0")
	runner.add_child(skel)
	var m: SwimModifier = SwimModifier.new()
	m.tuning = load("res://src/creature/lanternfish_swim_tuning.tres") as SwimTuning
	expect(not m.setup(skel), "setup returns false")
	expect(not m.ready_ok, "not ready")
	m.free()
	skel.queue_free()
