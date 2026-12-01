extends TestCase
## AvoidanceModel: hull push-out, flee, curious, purity, early out.

const DT: float = 1.0 / 60.0
const FLEE: String = "res://src/creature/avoidance_flee_tuning.tres"
const CURIOUS: String = "res://src/creature/avoidance_curious_tuning.tres"


func _sub_at(x: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, 0, 0))


func test_tuning_resources_load() -> void:
	expect_eq((load(FLEE) as AvoidanceTuning).mode, AvoidanceTuning.Mode.FLEE)
	expect_eq((load(CURIOUS) as AvoidanceTuning).mode, AvoidanceTuning.Mode.CURIOUS)


func test_creature_inside_hull_ends_outside_within_two_frames() -> void:
	var o: SubObstacle = SubObstacle.new()
	var xf: Transform3D = _sub_at(0.0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	for tuning_path: String in [FLEE, CURIOUS]:
		for i: int in 100:
			var t: AvoidanceTuning = load(tuning_path) as AvoidanceTuning
			var m: AvoidanceModel = AvoidanceModel.new(t)
			var p: Vector3 = Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-9, 9))
			var r: Dictionary = {}
			for f: int in 2:
				r = m.step(p, xf, Vector3.ZERO, DT, o)
			expect(not o.contains(xf, r["position"] as Vector3, t.body_radius - 0.01), "outside hull")


func test_flee_distance_grows_then_offset_recovers() -> void:
	var t: AvoidanceTuning = load(FLEE) as AvoidanceTuning
	var o: SubObstacle = SubObstacle.new()
	var m: AvoidanceModel = AvoidanceModel.new(t)
	var natural: Vector3 = Vector3(0, 0, 40)  # ahead of the hull end
	var sub_z: float = 0.0
	var last: float = -1.0
	var grew: bool = true
	var fled: bool = false
	for i: int in 240:
		sub_z += 3.0 * DT
		var xf: Transform3D = Transform3D(Basis.IDENTITY, Vector3(0, 0, sub_z))
		var r: Dictionary = m.step(natural, xf, Vector3(0, 0, 3), DT, o)
		var d: float = (r["position"] as Vector3).distance_to(o.axis_point(xf, r["position"] as Vector3))
		if i > 0 and d < o.hull_radius + t.trigger_radius and last >= 0.0 and d < last - 0.01:
			grew = false
		if (r["speed"] as float) > 1.0:
			fled = true
		last = d
	expect(grew, "distance does not shrink while inside trigger radius")
	expect(fled, "speed multiplier raised")
	expect(m.offset.length() > 0.0, "displaced")
	for i: int in 3000:
		m.step(natural, _sub_at(5000.0), Vector3.ZERO, DT, o)
		if m.offset == Vector3.ZERO:
			expect(i * DT < 60.0, "recovers within bounded time")
			return
	expect(false, "offset never returned to zero")


func test_curious_approaches_holds_then_leaves() -> void:
	var t: AvoidanceTuning = load(CURIOUS) as AvoidanceTuning
	var o: SubObstacle = SubObstacle.new()
	var m: AvoidanceModel = AvoidanceModel.new(t)
	var xf: Transform3D = _sub_at(0.0)
	var natural: Vector3 = Vector3(30, 0, 0)  # 26.5 m from the hull surface, inside the 40 m trigger
	var gaps: Array[float] = []
	var hold_frames: int = 0
	for i: int in int(60.0 / DT):
		var r: Dictionary = m.step(natural, xf, Vector3.ZERO, DT, o)
		var p: Vector3 = r["position"] as Vector3
		gaps.append(p.distance_to(o.axis_point(xf, p)) - o.hull_radius - t.body_radius)
		if m.state == AvoidanceModel.State.HOLD:
			hold_frames += 1
	var min_gap: float = gaps.min()
	expect(min_gap <= t.curious_standoff + 0.1, "approached to the stand-off: %f" % min_gap)
	expect(min_gap >= t.curious_standoff - 1.0, "did not press in past it: %f" % min_gap)
	expect(absf(float(hold_frames) * DT - t.hold_time) < 0.2, "held for the tuned time: %d" % hold_frames)
	expect(gaps[gaps.size() - 1] > min_gap + 5.0, "then its distance grows")


func test_fast_closing_sub_makes_curious_flee() -> void:
	var t: AvoidanceTuning = load(CURIOUS) as AvoidanceTuning
	var o: SubObstacle = SubObstacle.new()
	var m: AvoidanceModel = AvoidanceModel.new(t)
	var natural: Vector3 = Vector3(0, 0, 50)
	var fled: bool = false
	for i: int in 300:
		var xf: Transform3D = Transform3D(Basis.IDENTITY, Vector3(0, 0, 10.0 + 10.0 * DT * i))
		var r: Dictionary = m.step(natural, xf, Vector3(0, 0, 10), DT, o)
		if m.state == AvoidanceModel.State.FLEE:
			fled = true
	expect(fled, "fled a fast-closing sub")


func test_same_inputs_give_same_outputs() -> void:
	var t: AvoidanceTuning = load(CURIOUS) as AvoidanceTuning
	var o: SubObstacle = SubObstacle.new()
	var a: AvoidanceModel = AvoidanceModel.new(t)
	var b: AvoidanceModel = AvoidanceModel.new(t)
	for i: int in 600:
		var xf: Transform3D = _sub_at(-50.0 + float(i) * 0.1)
		var n: Vector3 = Vector3(5, 1, 20)
		var ra: Dictionary = a.step(n, xf, Vector3(6, 0, 0), DT, o)
		var rb: Dictionary = b.step(n, xf, Vector3(6, 0, 0), DT, o)
		expect(ra["position"] == rb["position"] and ra["speed"] == rb["speed"], "step %d identical" % i)


func test_far_sub_costs_no_hull_test() -> void:
	var t: AvoidanceTuning = load(FLEE) as AvoidanceTuning
	var o: SubObstacle = SubObstacle.new()
	var xf: Transform3D = _sub_at(10000.0)
	var models: Array[AvoidanceModel] = []
	for i: int in 500:
		models.append(AvoidanceModel.new(t))
	for m: AvoidanceModel in models:
		var r: Dictionary = m.step(Vector3(float(models.find(m)), 0, 0), xf, Vector3.ZERO, DT, o)
		expect(r["speed"] == 1.0, "unaffected")
	expect_eq(o.hull_tests, 0, "no hull test made")
