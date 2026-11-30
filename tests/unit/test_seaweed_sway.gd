extends TestCase
## The seaweed sway: formulas, per-instance and per-stipe phase, current, loud failure on a missing bone, the real asset.

const SCENE: String = "res://assets/models/organics/seaweed/seaweed.tscn"


func _make() -> Array:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	var sway: SeaweedSway = SeaweedSway.new()
	root.add_child(sway)
	runner.add_child(root)
	return [root, sway]


func _skel(root: Node3D) -> Skeleton3D:
	return root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


## Global rotation of a bone's pose relative to its global rest: the cumulative bend in skeleton space.
func _bend(skel: Skeleton3D, bone: String) -> Quaternion:
	var i: int = skel.find_bone(bone)
	return (skel.get_bone_global_pose(i).basis * skel.get_bone_global_rest(i).basis.inverse()).get_rotation_quaternion()


func _pos(skel: Skeleton3D, bone: String) -> Vector3:
	return skel.get_bone_global_pose(skel.find_bone(bone)).origin


func test_formulas() -> void:
	var t: SeaweedSwayTuning = SeaweedSwayTuning.new()
	var ph: float = 0.9
	var want: float = deg_to_rad(t.sway_deg[2]) * (1.0 + t.current_sway_gain * 0.5) * sin(ph - TAU * t.bone_lag * 2.0)
	expect_near(SeaweedSway.sway_angle(t, 2, ph, 0.5), want, 0.00001, "sway follows the formula")
	expect_near(SeaweedSway.lean_angle(t, 3, 1.0), deg_to_rad(t.lean_deg[3]), 0.00001, "full lean")
	expect_near(SeaweedSway.lean_angle(t, 3, 0.0), 0.0, 0.00001, "no lean in still water")
	expect_near(SeaweedSway.bend_angle(t, 1, ph, 0.3), SeaweedSway.lean_angle(t, 1, 0.3) + SeaweedSway.sway_angle(t, 1, ph, 0.3) + SeaweedSway.flutter_angle(t, 1, ph, 0.3), 0.00001, "bend is the sum")
	# the tip swings more than the base, the base is nearly planted
	expect(t.sway_deg[3] > t.sway_deg[0] and t.lean_deg[3] > t.lean_deg[0], "tip moves more than base")
	var peak_base: float = 0.0
	var peak_tip: float = 0.0
	for s: int in 100:
		var p: float = TAU * float(s) / 100.0
		peak_base = maxf(peak_base, absf(SeaweedSway.bend_angle(t, 0, p, 0.0)))
		peak_tip = maxf(peak_tip, absf(SeaweedSway.bend_angle(t, 3, p, 0.0)))
	expect(peak_tip > 3.0 * peak_base, "tip peak %f well above base peak %f" % [peak_tip, peak_base])


func test_stipes_differ_in_period_and_phase() -> void:
	var t: SeaweedSwayTuning = SeaweedSwayTuning.new()
	expect(not is_equal_approx(SeaweedSway.stipe_frequency(t, 0, 0.0), SeaweedSway.stipe_frequency(t, 1, 0.0)), "periods differ")
	expect(not is_equal_approx(SeaweedSway.stipe_phase_offset(t, 0), SeaweedSway.stipe_phase_offset(t, 1)), "phases differ")


func test_current_leans_downstream_and_speeds_sway() -> void:
	var t: SeaweedSwayTuning = SeaweedSwayTuning.new()
	expect(SeaweedSway.stipe_frequency(t, 2, 1.0) > SeaweedSway.stipe_frequency(t, 2, 0.0), "faster in a stronger current")
	expect(SeaweedSway.lean_angle(t, 3, 0.8) > SeaweedSway.lean_angle(t, 3, 0.3), "bigger lean in a stronger current")
	expect(absf(SeaweedSway.sway_angle(t, 3, 1.2, 1.0)) > absf(SeaweedSway.sway_angle(t, 3, 1.2, 0.0)), "bigger sway")
	var dir: Vector3 = SeaweedSway.bend_direction(t, Vector3(0.0, 5.0, -2.0), Vector3.UP)
	expect_near(dir.dot(Vector3(0.0, 0.0, -1.0)), 1.0, 0.0001, "flattened to horizontal, downstream")
	expect_near(SeaweedSway.bend_direction(t, Vector3.ZERO, Vector3.UP).dot(Vector3.RIGHT), 1.0, 0.0001, "rest direction when still")
	# on the real rig: the tip ends up on the downstream side
	var m: Array = _make()
	var sway: SeaweedSway = m[1]
	var sk: Skeleton3D = _skel(m[0])
	var node: Node3D = m[0]
	expect(sway.ready_ok, "bones found")
	var tip0: Vector3 = _pos(sk, "s0_3")
	sway.set_current(Vector3(0.0, 0.0, -1.0), 1.0)
	sway.pose()
	var moved: Vector3 = sk.global_transform.basis * (_pos(sk, "s0_3") - tip0)
	moved = node.global_transform.basis.inverse() * moved
	expect(moved.z < -0.01, "tip leans toward -Z: %s" % moved)
	node.queue_free()


func test_driven_bones_follow_the_formula_and_root_stays() -> void:
	var m: Array = _make()
	var sway: SeaweedSway = m[1]
	var sk: Skeleton3D = _skel(m[0])
	sway.set_start_phase(0.4)
	sway.set_current(Vector3.RIGHT, 0.6)
	sway.pose()
	var axis: Vector3 = sway.current_axis()
	var t: SeaweedSwayTuning = sway.tuning
	# stipe 1's first bone: its cumulative bend is exactly its own angle about the axis
	var q: Quaternion = _bend(sk, "s1_0")
	var want: Quaternion = Quaternion(axis, SeaweedSway.bend_angle(t, 0, sway.get_phase(1), 0.6))
	expect(q.is_equal_approx(want), "s1_0 bend %s expected %s" % [q, want])
	# and a bone further up: the cumulative bend is the sum of the angles below (same axis)
	var sum: float = 0.0
	for i: int in 3:
		sum += SeaweedSway.bend_angle(t, i, sway.get_phase(1), 0.6)
	expect(_bend(sk, "s1_2").is_equal_approx(Quaternion(axis, sum)), "s1_2 bend is the sum of the angles below")
	expect(_bend(sk, "root").is_equal_approx(Quaternion.IDENTITY), "root does not move")
	expect_near(_pos(sk, "root").length(), sk.get_bone_global_rest(sk.find_bone("root")).origin.length(), 0.00001, "root stays")
	# the tip moves more than the base
	var d_tip: float = (_pos(sk, "s1_3") - sk.get_bone_global_rest(sk.find_bone("s1_3")).origin).length()
	var d_base: float = (_pos(sk, "s1_0") - sk.get_bone_global_rest(sk.find_bone("s1_0")).origin).length()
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
	expect(not _pos(sa, "s0_3").is_equal_approx(_pos(sb, "s0_3")), "two instances differ")
	expect(not _pos(sa, "s0_3").is_equal_approx(_pos(sa, "s1_3") - sa.get_bone_global_rest(sa.find_bone("s1_3")).origin + sa.get_bone_global_rest(sa.find_bone("s0_3")).origin), "two stipes of a clump differ")
	a[0].queue_free()
	b[0].queue_free()


func test_phase_advances() -> void:
	var m: Array = _make()
	var sway: SeaweedSway = m[1]
	sway.set_start_phase(0.0)
	var before: float = sway.get_phase(2)
	sway.advance(0.5)
	expect(not is_equal_approx(before, sway.get_phase(2)), "phase moved")
	m[0].queue_free()


func test_a_run_of_frames_moves_the_tips() -> void:
	var m: Array = _make()
	var sway: SeaweedSway = m[1]
	var sk: Skeleton3D = _skel(m[0])
	sway.set_current(Vector3.RIGHT, 0.5)
	var lo: Vector3 = Vector3(INF, INF, INF)
	var hi: Vector3 = Vector3(-INF, -INF, -INF)
	for f: int in 120:
		sway.advance(0.1)
		sway.pose()
		var p: Vector3 = _pos(sk, "s3_3")
		lo = lo.min(p)
		hi = hi.max(p)
	expect((hi - lo).length() > 0.01, "the tip travelled %f" % (hi - lo).length())
	m[0].queue_free()


func test_missing_bone_fails_loudly() -> void:
	var m: Array = _make()
	var sway: SeaweedSway = m[1]
	var t: SeaweedSwayTuning = SeaweedSwayTuning.new()
	t.bone_format = "nope%d_%d"
	sway.tuning = t
	expect(not sway.setup(_skel(m[0])), "setup fails")
	expect(not sway.ready_ok, "not ready")
	sway.pose()
	m[0].queue_free()
