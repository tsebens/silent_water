extends TestCase
## The bullwhip kelp sways with the shared SeaweedSway and its own tuning: bones found by name, motion at a given time and
## setting, per-instance and per-stipe phase, and a loud failure on a missing bone.

const SCENE: String = "res://assets/models/organics/bullwhip_kelp/bullwhip_kelp.tscn"
const TUNING: String = "res://src/creature/bullwhip_kelp_sway_tuning.tres"


func _make() -> Array:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	var sway: SeaweedSway = SeaweedSway.new()
	sway.tuning = load(TUNING) as SeaweedSwayTuning
	root.add_child(sway)
	runner.add_child(root)
	return [root, sway]


func _skel(root: Node3D) -> Skeleton3D:
	return root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _bend(skel: Skeleton3D, bone: String) -> Quaternion:
	var i: int = skel.find_bone(bone)
	return (skel.get_bone_global_pose(i).basis * skel.get_bone_global_rest(i).basis.inverse()).get_rotation_quaternion()


func _pos(skel: Skeleton3D, bone: String) -> Vector3:
	return skel.get_bone_global_pose(skel.find_bone(bone)).origin


func test_tuning_matches_the_rig() -> void:
	var t: SeaweedSwayTuning = load(TUNING) as SeaweedSwayTuning
	expect(t != null, "tuning loads")
	expect_eq(t.stipe_count, 6)
	expect_eq(t.bones_per_stipe, 5)
	expect_eq(t.sway_deg.size(), 5)
	expect(t.sway_deg[4] > t.sway_deg[0] * 3.0, "the tip moves more than the base")


func test_finds_every_bone_by_name() -> void:
	var m: Array = _make()
	expect((m[1] as SeaweedSway).ready_ok, "all 30 chain bones found")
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
	expect(_bend(sk, "s0_0").is_equal_approx(Quaternion(axis, SeaweedSway.bend_angle(t, 0, sway.get_phase(0), 0.6))), "s0_0 follows the formula")
	var sum: float = 0.0
	for i: int in 4:
		sum += SeaweedSway.bend_angle(t, i, sway.get_phase(0), 0.6)
	expect(_bend(sk, "s0_3").is_equal_approx(Quaternion(axis, sum)), "s0_3 bend is the sum below it")
	expect(_bend(sk, "root").is_equal_approx(Quaternion.IDENTITY), "root does not move")
	var d_tip: float = (_pos(sk, "s0_4") - sk.get_bone_global_rest(sk.find_bone("s0_4")).origin).length()
	var d_base: float = (_pos(sk, "s0_0") - sk.get_bone_global_rest(sk.find_bone("s0_0")).origin).length()
	expect(d_tip > d_base * 2.0, "tip %f moves more than base %f" % [d_tip, d_base])
	m[0].queue_free()


func test_instances_and_stipes_differ() -> void:
	var a: Array = _make()
	var b: Array = _make()
	(a[1] as SeaweedSway).set_start_phase(0.3)
	(b[1] as SeaweedSway).set_start_phase(2.1)
	for m: Array in [a, b]:
		(m[1] as SeaweedSway).set_current(Vector3.RIGHT, 0.5)
		(m[1] as SeaweedSway).pose()
	var sa: Skeleton3D = _skel(a[0])
	var sb: Skeleton3D = _skel(b[0])
	expect(not _pos(sa, "s0_4").is_equal_approx(_pos(sb, "s0_4")), "two instances with different phases differ")
	expect(not _bend(sa, "s0_4").is_equal_approx(_bend(sa, "s1_4")), "the stipe and a blade chain of one plant differ")
	a[0].queue_free()
	b[0].queue_free()


func test_a_run_of_frames_moves_the_tips() -> void:
	var m: Array = _make()
	var sway: SeaweedSway = m[1]
	var sk: Skeleton3D = _skel(m[0])
	sway.set_current(Vector3.RIGHT, 0.5)
	var rest: Vector3 = sk.get_bone_global_rest(sk.find_bone("s5_4")).origin
	var far: float = 0.0
	for f: int in 120:
		sway.advance(0.1)
		sway.pose()
		far = maxf(far, (_pos(sk, "s5_4") - rest).length())
	expect(far > 0.05, "the tip moved %f m" % far)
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


func test_blade_chain_rides_on_the_stipe_top() -> void:
	var m: Array = _make()
	var sway: SeaweedSway = m[1]
	var sk: Skeleton3D = _skel(m[0])
	sway.set_start_phase(0.4)
	sway.set_current(Vector3.RIGHT, 0.6)
	sway.pose()
	var axis: Vector3 = sway.current_axis()
	var t: SeaweedSwayTuning = sway.tuning
	var sum: float = 0.0
	for i: int in 5:
		sum += SeaweedSway.bend_angle(t, i, sway.get_phase(0), 0.6)
	sum += SeaweedSway.bend_angle(t, 0, sway.get_phase(2), 0.6)
	expect(_bend(sk, "s2_0").is_equal_approx(Quaternion(axis, sum)), "a blade chain's first bone adds its own bend to the stipe's")
	m[0].queue_free()
