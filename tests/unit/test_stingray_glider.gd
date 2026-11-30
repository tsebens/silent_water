extends TestCase
## The stingray glide behaviour: bones follow the motion, per-instance phase, loud failure on a missing bone.

const SCENE: String = "res://src/creature/stingray_glider.tscn"


func _make() -> StingrayGlider:
	var s: StingrayGlider = (load(SCENE) as PackedScene).instantiate() as StingrayGlider
	runner.add_child(s)
	return s


func _skel(s: StingrayGlider) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


## Angle (radians) of a bone's pose about `axis`, relative to its rest.
func _angle_of(skel: Skeleton3D, bone: String, axis: Vector3) -> float:
	var i: int = skel.find_bone(bone)
	var q: Quaternion = skel.get_bone_rest(i).basis.get_rotation_quaternion().inverse() * skel.get_bone_pose_rotation(i)
	return q.get_euler(EULER_ORDER_YXZ).dot(axis)


func test_finds_every_bone() -> void:
	var s: StingrayGlider = _make()
	expect(s.ready_ok, "every bone found")
	s.free()


func test_driven_bones_follow_the_motion() -> void:
	var s: StingrayGlider = _make()
	var t: StingrayGlideTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	s.set_speed(0.7)
	s.set_turn(0.4)
	s.set_phase(1.1)
	s.pose()
	for k: int in t.left_wing_bones.size():
		var l: float = StingrayGlider.wing_flap(t, k, 1.1, 0.7, 0.4, 1.0)
		var r: float = StingrayGlider.wing_flap(t, k, 1.1, 0.7, 0.4, -1.0)
		expect(absf(_angle_of(skel, t.left_wing_bones[k], Vector3.BACK) - l) < 0.001, "%s follows the wave" % t.left_wing_bones[k])
		expect(absf(_angle_of(skel, t.right_wing_bones[k], Vector3.BACK) - r) < 0.001, "%s follows the wave" % t.right_wing_bones[k])
	for k: int in t.tail_bones.size():
		var w: float = StingrayGlider.tail_sway(t, k, 1.1, 0.7, 0.4)
		expect(absf(_angle_of(skel, t.tail_bones[k], Vector3.UP) - w) < 0.001, "%s trails" % t.tail_bones[k])
	var before: Quaternion = skel.get_bone_pose_rotation(skel.find_bone("wing_l3"))
	s.advance(0.5)
	s.pose()
	expect(skel.get_bone_pose_rotation(skel.find_bone("wing_l3")) != before, "wing tip moves with time")
	s.free()


func test_wave_runs_outward_and_tail_trails() -> void:
	var t: StingrayGlideTuning = StingrayGlideTuning.new()
	# Bone k reaches the same point of the wave later than bone k-1: its phase lags.
	var zero_a: float = StingrayGlider.wing_flap(t, 0, 0.0, 1.0, 0.0, 1.0)
	expect_near(zero_a, 0.0)
	expect(StingrayGlider.wing_flap(t, 1, 0.0, 1.0, 0.0, 1.0) < 0.0, "outer bone is still on the downswing at phase 0")
	var left: float = StingrayGlider.wing_flap(t, 2, 0.9, 1.0, 0.0, 1.0)
	expect_near(StingrayGlider.wing_flap(t, 2, 0.9, 1.0, 0.0, -1.0), -left)
	expect(StingrayGlider.frequency(t, 1.0) > StingrayGlider.frequency(t, 0.0), "faster at speed 1")
	expect(absf(StingrayGlider.wing_flap(t, 3, PI / 2.0 + TAU * t.wing_lag_per_bone * 3.0, 1.0, 0.0, 1.0)) > absf(StingrayGlider.wing_flap(t, 0, PI / 2.0, 1.0, 0.0, 1.0)), "tip flaps wider than root")


func test_two_instances_differ_in_phase() -> void:
	var a: StingrayGlider = _make()
	var b: StingrayGlider = _make()
	expect(not is_equal_approx(a.get_phase(), b.get_phase()), "start phases differ")
	a.set_speed(1.0)
	b.set_speed(1.0)
	a.pose()
	b.pose()
	var qa: Quaternion = _skel(a).get_bone_pose_rotation(_skel(a).find_bone("wing_l3"))
	var qb: Quaternion = _skel(b).get_bone_pose_rotation(_skel(b).find_bone("wing_l3"))
	expect(not qa.is_equal_approx(qb), "poses differ")
	a.free()
	b.free()


func test_missing_bone_fails_loudly() -> void:
	var skel: Skeleton3D = Skeleton3D.new()
	skel.add_bone("wing_l0")
	runner.add_child(skel)
	var g: StingrayGlider = StingrayGlider.new()
	expect(not g.setup(skel), "setup returns false")
	expect(not g.ready_ok, "not ready")
	g.free()
	skel.queue_free()
