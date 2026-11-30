extends TestCase
## The sea pen sways with the shared SeaweedSway and its own, stiffer and slower tuning: bones found by name, motion at a
## given time and setting, per-instance and per-chain phase, and a loud failure on a missing bone.

const SCENE: String = "res://src/creature/tube_worms_placed.tscn"
const TUNING: String = "res://src/creature/tube_worms_sway_tuning.tres"


func _make() -> Array:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var sway: SeaweedSway = root.get_node("SeaweedSway") as SeaweedSway
	return [root, sway]


func _skel(root: Node3D) -> Skeleton3D:
	return root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _bend(skel: Skeleton3D, bone: String) -> Quaternion:
	var i: int = skel.find_bone(bone)
	return (skel.get_bone_global_pose(i).basis * skel.get_bone_global_rest(i).basis.inverse()).get_rotation_quaternion()


func _pos(skel: Skeleton3D, bone: String) -> Vector3:
	return skel.get_bone_global_pose(skel.find_bone(bone)).origin


func test_tuning_is_stiffer_and_slower_than_seaweed() -> void:
	var t: SeaweedSwayTuning = load(TUNING) as SeaweedSwayTuning
	var w: SeaweedSwayTuning = load("res://src/creature/seaweed_sway_tuning.tres") as SeaweedSwayTuning
	expect_eq(t.stipe_count, 14)
	expect_eq(t.bones_per_stipe, 3)
	expect(t.sway_frequency < w.sway_frequency, "slower")
	expect(t.sway_deg[2] < w.sway_deg[w.sway_deg.size() - 1], "stiffer")
	expect(t.sway_deg[2] > t.sway_deg[0] * 3.0, "the tip moves more than the base")


func test_placed_scene_has_sway_beside_the_model() -> void:
	var m: Array = _make()
	var sway: SeaweedSway = m[1]
	expect(sway != null, "sway node")
	expect(sway.get_parent().find_children("*", "Skeleton3D", true, false).size() == 1, "skeleton under the sway's parent")
	expect(sway.ready_ok, "all 42 chain bones found")
	m[0].queue_free()


func test_driven_bones_follow_the_formula_and_root_stays() -> void:
	var m: Array = _make()
	var sway: SeaweedSway = m[1]
	var sk: Skeleton3D = _skel(m[0])
	sway.set_start_phase(0.4)
	sway.set_current(Vector3.RIGHT, 0.6)
	sway.pose()
	var axis: Vector3 = sway.current_axis()
	var t: SeaweedSwayTuning = sway.tuning
	expect(_bend(sk, "s2_0").is_equal_approx(Quaternion(axis, SeaweedSway.bend_angle(t, 0, sway.get_phase(2), 0.6))), "s2_0 follows the formula")
	var sum: float = 0.0
	for i: int in 3:
		sum += SeaweedSway.bend_angle(t, i, sway.get_phase(0), 0.6)
	expect(_bend(sk, "s0_2").is_equal_approx(Quaternion(axis, sum)), "s0_3 bend is the sum below it")
	expect(_bend(sk, "root").is_equal_approx(Quaternion.IDENTITY), "root does not move")
	var d_tip: float = (_pos(sk, "s0_2") - sk.get_bone_global_rest(sk.find_bone("s0_2")).origin).length()
	var d_base: float = (_pos(sk, "s0_0") - sk.get_bone_global_rest(sk.find_bone("s0_0")).origin).length()
	expect(d_tip > d_base * 2.0, "tip %f moves more than base %f" % [d_tip, d_base])
	m[0].queue_free()


func test_instances_and_chains_differ() -> void:
	var a: Array = _make()
	var b: Array = _make()
	(a[1] as SeaweedSway).set_start_phase(0.3)
	(b[1] as SeaweedSway).set_start_phase(2.1)
	for m: Array in [a, b]:
		(m[1] as SeaweedSway).set_current(Vector3.RIGHT, 0.5)
		(m[1] as SeaweedSway).pose()
	var sa: Skeleton3D = _skel(a[0])
	var sb: Skeleton3D = _skel(b[0])
	expect(not _pos(sa, "s0_2").is_equal_approx(_pos(sb, "s0_2")), "two instances with different phases differ")
	expect(not _bend(sa, "s0_2").is_equal_approx(_bend(sa, "s1_2")), "two chains of one plant differ")
	a[0].queue_free()
	b[0].queue_free()


func test_random_start_phase_per_instance() -> void:
	var a: Array = _make()
	var b: Array = _make()
	expect(not is_equal_approx((a[1] as SeaweedSway).get_phase(0), (b[1] as SeaweedSway).get_phase(0)), "instances start at random phases")
	a[0].queue_free()
	b[0].queue_free()


func test_a_run_of_frames_moves_the_tips() -> void:
	var m: Array = _make()
	var sway: SeaweedSway = m[1]
	var sk: Skeleton3D = _skel(m[0])
	sway.set_current(Vector3.RIGHT, 0.5)
	var rest: Vector3 = sk.get_bone_global_rest(sk.find_bone("s3_2")).origin
	var far: float = 0.0
	for f: int in 300:
		sway.advance(0.1)
		sway.pose()
		far = maxf(far, (_pos(sk, "s3_2") - rest).length())
	expect(far > 0.002, "the tip moved %f m" % far)
	m[0].queue_free()


func test_missing_bone_fails_loudly() -> void:
	var m: Array = _make()
	var sway: SeaweedSway = m[1]
	var t: SeaweedSwayTuning = (load(TUNING) as SeaweedSwayTuning).duplicate() as SeaweedSwayTuning
	t.bone_format = "nope%d_%d"
	sway.tuning = t
	expect(not sway.setup(_skel(m[0])), "setup fails")
	expect(not sway.ready_ok, "not ready")
	sway.pose()
	m[0].queue_free()
