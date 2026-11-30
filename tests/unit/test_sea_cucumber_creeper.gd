extends TestCase
## The sea cucumber movement behaviour: formulas, per-instance phase, loud failure on a missing bone, the creep, the floor.

const SCENE: String = "res://src/creature/sea_cucumber_creeper.tscn"


func _make() -> SeaCucumberCreeper:
	var s: SeaCucumberCreeper = (load(SCENE) as PackedScene).instantiate() as SeaCucumberCreeper
	runner.add_child(s)
	return s


func _skel(s: SeaCucumberCreeper) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _delta(skel: Skeleton3D, bone: String) -> Quaternion:
	var i: int = skel.find_bone(bone)
	return skel.get_bone_rest(i).basis.get_rotation_quaternion().inverse() * skel.get_bone_pose_rotation(i)


func test_wrapper_has_skeleton_and_active_behaviour() -> void:
	var s: SeaCucumberCreeper = _make()
	expect(s.find_children("*", "Skeleton3D", true, false).size() == 1, "one Skeleton3D")
	expect(s.ready_ok, "every bone found")
	expect(s.tuning != null, "default tuning set")
	expect(s.is_processing(), "processing")
	s.free()


func test_default_tuning_resource_loads() -> void:
	var t: SeaCucumberTuning = load("res://src/creature/sea_cucumber_tuning.tres") as SeaCucumberTuning
	expect(t != null, "tuning resource loads")
	if t != null:
		expect(t.ripple_frequency < 0.2, "the ripple is slow")
		expect(t.creep_speed < 0.02, "the creep is very slow")
		expect(t.lift_deg.size() == t.bone_count, "a peak per bone")


func test_formulas() -> void:
	var t: SeaCucumberTuning = SeaCucumberTuning.new()
	for i: int in t.bone_count:
		for n: int in 32:
			var ph: float = TAU * float(n) / 32.0
			var c: float = SeaCucumberCreeper.cumulative_lift(t, i, ph, 1.0)
			expect(c >= 0.0, "never presses down")
			expect(c <= deg_to_rad(t.lift_deg[i]) + 0.0001, "within its peak")
			expect_near(SeaCucumberCreeper.cumulative_lift(t, i, ph, 0.0), 0.0, 0.00001, "no intensity, no ripple")
			expect_near(SeaCucumberCreeper.cumulative_lift(t, i, ph, 0.5), c * 0.5, 0.00001, "height scales with intensity")
	expect_near(SeaCucumberCreeper.cumulative_lift(t, 0, PI / 2.0, 1.0), deg_to_rad(t.lift_deg[0]), 0.0001, "peak at a quarter cycle")
	expect_near(SeaCucumberCreeper.creep_speed(t, 0.5), t.creep_speed * 0.5, 0.00001, "creep scales with intensity")
	expect_near(SeaCucumberCreeper.creep_speed(t, 0.0), 0.0, 0.00001, "no intensity, no creep")


func test_driven_bones_follow_formula() -> void:
	var s: SeaCucumberCreeper = _make()
	var t: SeaCucumberTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	s.set_phase(0.7)
	s.set_intensity(0.8)
	s.pose()
	var prev: float = 0.0
	for i: int in t.bone_count:
		var cum: float = SeaCucumberCreeper.cumulative_lift(t, i, 0.7, 0.8)
		var q: Quaternion = _delta(skel, t.spine_bone_format % i)
		expect_near(q.get_angle(), absf(cum - prev), 0.001, "spine%d turn matches formula" % i)
		prev = cum
	s.free()


func test_phases_differ_between_instances() -> void:
	var a: SeaCucumberCreeper = _make()
	var b: SeaCucumberCreeper = _make()
	expect(absf(a.get_phase() - b.get_phase()) > 0.0001, "two instances start at different phases")
	a.set_intensity(1.0)
	b.set_intensity(1.0)
	a.pose()
	b.pose()
	var moved: bool = false
	for i: int in a.tuning.bone_count:
		var n: String = a.tuning.spine_bone_format % i
		if not _delta(_skel(a), n).is_equal_approx(_delta(_skel(b), n)):
			moved = true
	expect(moved, "the posed spines differ")
	a.free()
	b.free()


func test_missing_bone_fails_loudly() -> void:
	var s: SeaCucumberCreeper = _make()
	var t: SeaCucumberTuning = SeaCucumberTuning.new()
	t.spine_bone_format = "vertebra%d"
	s.tuning = t
	expect(not s.setup(_skel(s)), "setup refuses a skeleton without the named bones")
	expect(not s.ready_ok, "not ready")
	s.free()


func test_creep_moves_along_the_heading_only_with_intensity() -> void:
	var s: SeaCucumberCreeper = _make()
	s.set_intensity(0.0)
	var start: Vector3 = s.position
	s._process(0.1)
	expect_near((s.position - start).length(), 0.0, 0.00001, "still at intensity 0")
	s.set_intensity(1.0)
	s._process(0.1)
	var moved: Vector3 = s.position - start
	expect_near(moved.length(), s.tuning.creep_speed * 0.1, 0.00005, "creeps at the tuned speed")
	expect(moved.normalized().dot(s.transform.basis.orthonormalized() * s.heading()) > 0.99, "toward the mouth")
	s.free()


func test_body_never_sinks_below_the_floor() -> void:
	var s: SeaCucumberCreeper = _make()
	s.set_intensity(1.0)
	var skel: Skeleton3D = _skel(s)
	var lowest: float = INF
	for n: int in 48:
		s.set_phase(TAU * float(n) / 48.0)
		s.pose()
		skel.force_update_all_bone_transforms()
		for i: int in s.tuning.bone_count:
			var g: Transform3D = skel.get_bone_global_pose(i) * skel.get_bone_global_rest(i).affine_inverse()
			for probe: Vector3 in _underside_probes(skel, i):
				lowest = minf(lowest, (g * probe).y)
	expect(lowest > -0.0005, "the underside stays on or above Y=0: %f" % lowest)
	s.free()


## Rest-pose underside points (floor level) in front of and behind a bone's head, which that bone drives.
func _underside_probes(skel: Skeleton3D, bone: int) -> Array[Vector3]:
	var head: Vector3 = skel.get_bone_global_rest(bone).origin
	var out: Array[Vector3] = []
	for dz: float in [-0.02, 0.0, 0.02, 0.04]:
		for dx: float in [-0.03, 0.0, 0.03]:
			out.append(Vector3(dx, 0.0, head.z + dz))
	return out
