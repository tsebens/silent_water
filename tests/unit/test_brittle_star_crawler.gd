extends TestCase
## The brittle star movement behaviour: formulas, per-instance phase, loud failure on a missing bone, the crawl, the floor.

const SCENE: String = "res://src/creature/brittle_star_crawler.tscn"


func _make() -> SeaStarCrawler:
	var s: SeaStarCrawler = (load(SCENE) as PackedScene).instantiate() as SeaStarCrawler
	runner.add_child(s)
	return s


func _skel(s: SeaStarCrawler) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


## The pose's turn away from rest, as a rotation, in the bone's own frame.
func _delta(skel: Skeleton3D, bone: String) -> Quaternion:
	var i: int = skel.find_bone(bone)
	return skel.get_bone_rest(i).basis.get_rotation_quaternion().inverse() * skel.get_bone_pose_rotation(i)


func _tip_y(skel: Skeleton3D, arm: int, t: SeaStarTuning) -> float:
	return skel.get_bone_global_pose(skel.find_bone(t.arm_bone_format % [arm, t.bones_per_arm - 1])).origin.y


func test_wrapper_has_skeleton_and_active_behaviour() -> void:
	var s: SeaStarCrawler = _make()
	expect(s.find_children("*", "Skeleton3D", true, false).size() == 1, "one Skeleton3D")
	expect(s.ready_ok, "every bone found")
	expect(s.tuning != null, "default tuning set")
	expect(s.is_processing(), "processing")
	s.free()


func test_default_tuning_resource_loads() -> void:
	var t: SeaStarTuning = load("res://src/creature/brittle_star_tuning.tres") as SeaStarTuning
	expect(t != null, "tuning resource loads")
	if t != null:
		expect(t.flex_frequency < 0.2, "arm flex is slow")
		expect(t.arm_count == 5 and t.bones_per_arm == 8, "five arms of eight bones")
		for a: PackedFloat32Array in [t.lift_deg, t.side_deg, t.lead_lift_deg]:
			expect(a.size() == t.bones_per_arm, "per-bone array matches the bone count")
		expect(t.crawl_speed < 0.01, "the glide is very slow")


func test_driven_bones_follow_formula() -> void:
	var s: SeaStarCrawler = _make()
	var t: SeaStarTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	for k: int in t.arm_count:
		s.set_phase(k, 0.4 + float(k))
	s.set_step_phase(0.9)
	s.set_crawl(0.0)
	s.pose()
	# With the bone's lift and vertical axes known only to the script, check the turn's size: sqrt(lift^2 + yaw^2) bounds it
	# and the angle matches both formulas combined when the two axes are perpendicular (they are: horizontal vs vertical).
	for k: int in t.arm_count:
		for i: int in t.bones_per_arm:
			var lift: float = SeaStarCrawler.flex_lift(t, i, 0.4 + float(k))
			var yaw: float = SeaStarCrawler.side_bend(t, i, 0.4 + float(k))
			var q: Quaternion = _delta(skel, t.arm_bone_format % [k, i])
			expect(absf(q.get_angle()) <= absf(lift) + absf(yaw) + 0.001, "arm%d_%d turn within formula" % [k, i])
			expect(absf(q.get_angle() - sqrt(lift * lift + yaw * yaw)) < 0.05 + 0.5 * absf(lift * yaw), "arm%d_%d turn matches formula" % [k, i])
	s.free()


func test_formulas() -> void:
	var t: SeaStarTuning = SeaStarTuning.new()
	for i: int in t.bones_per_arm:
		for n: int in 32:
			var ph: float = TAU * float(n) / 32.0
			expect(SeaStarCrawler.flex_lift(t, i, ph) >= 0.0, "idle curl never presses down")
			expect(SeaStarCrawler.flex_lift(t, i, ph) <= deg_to_rad(t.lift_deg[i]) + 0.0001, "idle curl within its peak")
			expect(absf(SeaStarCrawler.side_bend(t, i, ph)) <= deg_to_rad(t.side_deg[i]) + 0.0001, "bend within its peak")
	expect_near(SeaStarCrawler.flex_lift(t, 0, PI / 2.0), deg_to_rad(t.lift_deg[0]), 0.0001, "peak at a quarter cycle")
	expect_near(SeaStarCrawler.side_bend(t, 0, 0.0), 0.0, 0.0001, "no bend at phase 0")
	expect_near(SeaStarCrawler.glide_speed(t, 0.5), t.crawl_speed * 0.5, 0.00001, "glide scales with crawl")
	expect_near(SeaStarCrawler.glide_speed(t, 0.0), 0.0, 0.00001, "no crawl, no glide")
	var top: float = PI / 2.0
	expect(SeaStarCrawler.lead_lift(t, 3, top, top, 1.0) > SeaStarCrawler.lead_lift(t, 3, top, top, 0.2), "crawl raises the leading lift")
	expect(SeaStarCrawler.lead_lift(t, 3, top, top, 1.0) > SeaStarCrawler.trail_lift(t, 3, 4, top, top, 1.0), "the lead lifts more than the trailers")


func test_phases_differ_between_instances() -> void:
	var a: SeaStarCrawler = _make()
	var b: SeaStarCrawler = _make()
	var differ: bool = false
	for k: int in a.tuning.arm_count:
		if absf(a.get_phase(k) - b.get_phase(k)) > 0.0001:
			differ = true
	expect(differ, "two instances start at different phases")
	expect(absf(a.get_phase(0) - a.get_phase(1)) > 0.0001, "arms start on their own phases")
	a.pose()
	b.pose()
	var sa: Skeleton3D = _skel(a)
	var sb: Skeleton3D = _skel(b)
	var moved: bool = false
	for k: int in a.tuning.arm_count:
		var n: String = a.tuning.arm_bone_format % [k, 3]
		if not _delta(sa, n).is_equal_approx(_delta(sb, n)):
			moved = true
	expect(moved, "the posed arms differ")
	a.free()
	b.free()


func test_missing_bone_fails_loudly() -> void:
	var s: SeaStarCrawler = _make()
	var t: SeaStarTuning = SeaStarTuning.new()
	t.arm_bone_format = "limb%d_%d"
	s.tuning = t
	expect(not s.setup(_skel(s)), "setup refuses a skeleton without the named bones")
	expect(not s.ready_ok, "not ready")
	s.free()


func test_crawl_glides_and_lifts_the_lead() -> void:
	var s: SeaStarCrawler = _make()
	var t: SeaStarTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	for k: int in t.arm_count:
		s.set_phase(k, 0.0)
	s.set_step_phase(PI / 2.0)
	s.set_crawl(0.0)
	s.pose()
	var idle_tip: float = _tip_y(skel, t.lead_arm, t)
	s.set_crawl(1.0)
	s.pose()
	expect(_tip_y(skel, t.lead_arm, t) > idle_tip + 0.003, "crawling lifts the leading tip")
	var other: int = (t.lead_arm + 1) % t.arm_count
	s.set_crawl(1.0)
	s.pose()
	expect(_tip_y(skel, t.lead_arm, t) > _tip_y(skel, other, t) , "lead tip above a trailing tip")
	var before: Vector3 = s.position
	s.set_crawl(0.5)
	s._process(0.1)
	var slow: float = (s.position - before).length()
	before = s.position
	s.set_crawl(1.0)
	s._process(0.1)
	var fast: float = (s.position - before).length()
	expect(fast > slow and slow > 0.0, "more crawl, faster glide")
	expect_near(fast, t.crawl_speed * 0.1, 0.00001, "full crawl glides at crawl_speed")
	expect(s.heading().dot(Vector3.BACK) > 0.9, "arm 0 leads along +Z")
	s.set_crawl(0.0)
	before = s.position
	s._process(0.1)
	expect_near((s.position - before).length(), 0.0, 0.00001, "no crawl, no glide")
	s.free()


func test_underside_stays_above_the_floor() -> void:
	var s: SeaStarCrawler = _make()
	var t: SeaStarTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	var rest_low: float = INF
	for b: int in skel.get_bone_count():
		rest_low = minf(rest_low, skel.get_bone_global_rest(b).origin.y)
	var low: float = INF
	for c: float in [0.0, 0.5, 1.0]:
		s.set_crawl(c)
		for n: int in 60:
			s.advance(0.7)
			s.pose()
			for b: int in skel.get_bone_count():
				low = minf(low, skel.get_bone_global_pose(b).origin.y)
	expect(low >= rest_low - 0.0005, "no bone dips below its rest height: %f vs %f" % [low, rest_low])
	expect(rest_low >= -0.0001, "rest pose is on or above Y=0")
	expect(t.arm_count == 5, "five arms")
	s.free()
