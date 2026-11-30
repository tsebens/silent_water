extends TestCase
## The sea anemone sway: formulas, per-instance phase, loud failure on a missing bone, current, withdraw, the real asset.

const SCENE: String = "res://src/creature/sea_anemone_swayer.tscn"


func _make() -> SeaAnemoneSwayer:
	var s: SeaAnemoneSwayer = (load(SCENE) as PackedScene).instantiate() as SeaAnemoneSwayer
	runner.add_child(s)
	return s


func _skel(s: SeaAnemoneSwayer) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _delta(skel: Skeleton3D, bone: String) -> Quaternion:
	var i: int = skel.find_bone(bone)
	return skel.get_bone_rest(i).basis.get_rotation_quaternion().inverse() * skel.get_bone_pose_rotation(i)


## Global position of a bone's head in the skeleton's frame.
func _pos(skel: Skeleton3D, bone: String) -> Vector3:
	return skel.get_bone_global_pose(skel.find_bone(bone)).origin


## Mean horizontal distance of every sector bone's tail-side point (head plus its pose direction) from the axis.
func _crown_reach(skel: Skeleton3D) -> float:
	var sum: float = 0.0
	var n: int = 0
	for r: int in range(1, 6):
		for k: int in r + 1:
			var g: Transform3D = skel.get_bone_global_pose(skel.find_bone("s%d_%d" % [r, k]))
			var tip: Vector3 = g.origin + g.basis * (skel.get_bone_global_rest(skel.find_bone("s%d_%d" % [r, k])).basis.inverse() * Vector3.UP) * 0.03
			sum += Vector2(tip.x, tip.z).length()
			n += 1
	return sum / float(n)


func test_wrapper_has_skeleton_and_active_behaviour() -> void:
	var s: SeaAnemoneSwayer = _make()
	expect(s.find_children("*", "Skeleton3D", true, false).size() == 1, "one Skeleton3D")
	expect(s.ready_ok, "every bone found")
	expect(s.is_processing(), "processing")
	var t: AnemoneSwayTuning = load("res://src/creature/anemone_sway_tuning.tres") as AnemoneSwayTuning
	expect(t != null and t.sector_counts.size() == 5, "tuning resource loads")
	s.free()


func test_formulas() -> void:
	var t: AnemoneSwayTuning = AnemoneSwayTuning.new()
	# the wave runs round the crown: neighbouring sectors differ in phase by wave_turns * their angle gap
	var gap: float = AnemoneSwayModel.wave_phase(t, 4, 0, 1.0) - AnemoneSwayModel.wave_phase(t, 4, 1, 1.0)
	expect_near(gap, t.wave_turns * TAU / float(t.sector_counts[4]), 0.0001, "phase steps by the sector gap")
	# and lags outward ring by ring
	var lag: float = AnemoneSwayModel.wave_phase(t, 0, 0, 0.0) - AnemoneSwayModel.wave_phase(t, 1, 0, 0.0)
	expect_near(lag - t.wave_turns * (AnemoneSwayModel.sector_angle(t, 1, 0) - AnemoneSwayModel.sector_angle(t, 0, 0)), TAU * t.ring_lag, 0.0001, "outer rings lag")
	# sway is sin/cos of that phase, scaled by the ring's amplitude
	var ph: float = AnemoneSwayModel.wave_phase(t, 2, 1, 0.7)
	var sw: Vector2 = AnemoneSwayModel.sway(t, 2, 1, 0.7, 0.0, 0.0)
	expect_near(sw.x, deg_to_rad(t.sway_deg[2]) * sin(ph), 0.00001, "radial sway")
	expect_near(sw.y, deg_to_rad(t.sway_deg[2]) * t.tangent_ratio * cos(ph), 0.00001, "tangential sway")
	# outer rings move more
	var peak_in: float = 0.0
	var peak_out: float = 0.0
	for n: int in 64:
		var c: float = TAU * float(n) / 64.0
		peak_in = maxf(peak_in, absf(AnemoneSwayModel.sway(t, 0, 0, c, 0.0, 0.0).x))
		peak_out = maxf(peak_out, absf(AnemoneSwayModel.sway(t, 4, 0, c, 0.0, 0.0).x))
	expect(peak_out > peak_in * 2.0, "the outer ring sways more")
	expect_near(AnemoneSwayModel.column_lean(t, 1, 1.0), deg_to_rad(t.column_lean_deg[1]), 0.00001, "full lean")
	expect_near(AnemoneSwayModel.column_lean(t, 1, 0.0), 0.0, 0.00001, "no current, no lean")
	expect_near(AnemoneSwayModel.column_scale(t, 1.0), 1.0 - t.column_shorten, 0.00001, "shortened")
	# withdraw: in, hold, out
	expect_near(AnemoneSwayModel.withdraw_amount(t, -1.0), 0.0, 0.00001, "idle")
	expect_near(AnemoneSwayModel.withdraw_amount(t, t.withdraw_in_s + 0.1), 1.0, 0.00001, "held")
	expect_near(AnemoneSwayModel.withdraw_amount(t, AnemoneSwayModel.withdraw_duration(t)), 0.0, 0.00001, "relaxed")
	var mid: float = AnemoneSwayModel.withdraw_amount(t, t.withdraw_in_s + t.withdraw_hold_s + t.withdraw_out_s * 0.5)
	expect(mid > 0.3 and mid < 0.7, "half way back: %f" % mid)


func test_driven_bones_follow_formula() -> void:
	var s: SeaAnemoneSwayer = _make()
	var t: AnemoneSwayTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	s.set_clock(1.3)
	s.pose()
	for r: int in range(1, 6):
		for k: int in r + 1:
			var sw: Vector2 = AnemoneSwayModel.sway(t, r - 1, k, 1.3, 0.0, 0.0)
			var q: Quaternion = _delta(skel, "s%d_%d" % [r, k])
			expect_near(q.get_angle(), sw.length(), 0.01, "s%d_%d turns by its sway" % [r, k])
	s.free()


func test_phases_differ_between_instances() -> void:
	var a: SeaAnemoneSwayer = _make()
	var b: SeaAnemoneSwayer = _make()
	expect(absf(a.get_clock() - b.get_clock()) > 0.0001, "two instances start at different phases")
	a.pose()
	b.pose()
	expect(not _delta(_skel(a), "s5_0").is_equal_approx(_delta(_skel(b), "s5_0")), "the posed crowns differ")
	a.free()
	b.free()


func test_missing_bone_fails_loudly() -> void:
	var s: SeaAnemoneSwayer = _make()
	var t: AnemoneSwayTuning = AnemoneSwayTuning.new()
	t.sector_format = "tent%d_%d"
	s.tuning = t
	expect(not s.setup(_skel(s)), "setup refuses a skeleton without the named bones")
	expect(not s.ready_ok, "not ready")
	var u: AnemoneSwayTuning = AnemoneSwayTuning.new()
	u.column_bones = [&"col_0", &"stalk"]
	s.tuning = u
	expect(not s.setup(_skel(s)), "a missing column bone fails too")
	s.free()


func test_current_leans_downstream() -> void:
	var s: SeaAnemoneSwayer = _make()
	var skel: Skeleton3D = _skel(s)
	s.pose()
	var rest_top: Vector3 = _pos(skel, "col_1") + skel.get_bone_global_pose(skel.find_bone("col_1")).basis * Vector3.UP * 0.0
	var rest_tip: Vector3 = skel.get_bone_global_pose(skel.find_bone("s1_0")).origin
	for dir: Vector3 in [Vector3.RIGHT, Vector3.FORWARD, Vector3(-1, 0, 1)]:
		s.set_current(dir, 1.0)
		s.pose()
		var tip: Vector3 = skel.get_bone_global_pose(skel.find_bone("s1_0")).origin
		var moved: Vector3 = tip - rest_tip
		moved.y = 0.0
		expect(moved.dot(dir.normalized()) > 0.003, "crown moves downstream for %s: %s" % [dir, moved])
	s.set_current(Vector3.RIGHT, 0.0)
	s.pose()
	expect_near((skel.get_bone_global_pose(skel.find_bone("s1_0")).origin - rest_tip).length(), 0.0, 0.0001, "no strength, no lean")
	expect(rest_top.is_finite(), "finite")
	s.free()


func test_withdraw_pulls_in_then_relaxes() -> void:
	var s: SeaAnemoneSwayer = _make()
	var t: AnemoneSwayTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	s.set_clock(0.0)
	s.pose()
	var top: float = _pos(skel, "s1_0").y
	var reach: float = _crown_reach(skel)
	s.withdraw()
	s.advance(t.withdraw_in_s + 0.1)
	s.pose()
	expect_near(s.withdraw_amount(), 1.0, 0.0001, "fully withdrawn")
	expect(_pos(skel, "s1_0").y < top - 0.01, "the column is shorter")
	expect(_crown_reach(skel) < reach - 0.01, "the crown is pulled in")
	s.advance(AnemoneSwayModel.withdraw_duration(t))
	s.set_clock(0.0)
	s.pose()
	expect_near(s.withdraw_amount(), 0.0, 0.0001, "relaxed")
	expect_near(_pos(skel, "s1_0").y, top, 0.0005, "column back to rest height")
	expect_near(_crown_reach(skel), reach, 0.0005, "crown back to rest")
	s.free()


func test_headless_run_moves_the_bones() -> void:
	var s: SeaAnemoneSwayer = _make()
	var skel: Skeleton3D = _skel(s)
	s.set_current(Vector3.RIGHT, 0.5)
	var seen: Array[Quaternion] = []
	for n: int in 20:
		s._process(0.1)
		seen.append(skel.get_bone_pose_rotation(skel.find_bone("s5_2")))
	var changed: bool = false
	for q: Quaternion in seen:
		if not q.is_equal_approx(seen[0]):
			changed = true
	expect(changed, "the outer ring moves over a short run")
	s.free()
