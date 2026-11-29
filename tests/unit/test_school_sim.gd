extends TestCase

const DT: float = 1.0 / 30.0
const TUNING_PATH: String = "res://src/creature/herring_school_tuning.tres"

var t: SchoolTuning


func before_each() -> void:
	t = load(TUNING_PATH) as SchoolTuning


func _run(s: SchoolSim.State, seconds: float, on_step: Callable = Callable()) -> void:
	for i: int in range(int(round(seconds / DT))):
		SchoolSim.step(s, t, DT)
		if on_step.is_valid():
			on_step.call(s)


func test_tuning_loads_with_twelve() -> void:
	expect(t != null, "tuning loads")
	expect_eq(t.count, 12)
	expect(t.fish_scene != null, "fish scene set")
	expect_eq(SchoolSim.make_state(t).count(), 12)


func test_count_builds_that_many_agents() -> void:
	t.count = 5
	expect_eq(SchoolSim.make_state(t).count(), 5)
	t.count = 30
	expect_eq(SchoolSim.make_state(t).count(), 30)


func test_school_stays_bounded_around_centroid() -> void:
	var s: SchoolSim.State = SchoolSim.make_state(t)
	var worst: Array[float] = [0.0]
	_run(s, 60.0, func(st: SchoolSim.State) -> void:
		var c: Vector3 = SchoolSim.centroid(st)
		for p: Vector3 in st.positions:
			worst[0] = maxf(worst[0], p.distance_to(c)))
	expect(worst[0] < 12.0, "max distance from centroid %f must be < 12 m" % worst[0])


func test_centroid_follows_guide_and_laps() -> void:
	var s: SchoolSim.State = SchoolSim.make_state(t)
	var worst: Array[float] = [0.0]
	_run(s, 150.0, func(st: SchoolSim.State) -> void:
		if st.time < 20.0:
			return
		var c: Vector3 = SchoolSim.centroid(st)
		var g: Vector3 = SchoolSim.guide_position(st, t)
		worst[0] = maxf(worst[0], c.distance_to(g)))
	expect(worst[0] < 12.0, "centroid within 12 m of guide, worst %f" % worst[0])
	# Lap count: angle swept by the school's centroid around the circle centre.
	var c2: Vector3 = SchoolSim.centroid(s) - t.circle_centre
	var school_angle: float = atan2(c2.z, c2.x)
	var guide_wrapped: float = fposmod(s.guide_angle, TAU)
	var diff: float = absf(wrapf(school_angle - guide_wrapped, -PI, PI))
	expect(diff < 0.6, "school angle within 0.6 rad of guide, got %f" % diff)
	expect(s.guide_angle / TAU >= 2.0, "at least two laps in 150 s, got %f" % (s.guide_angle / TAU))


func test_no_two_fish_collide() -> void:
	var s: SchoolSim.State = SchoolSim.make_state(t)
	var closest: Array[float] = [INF]
	_run(s, 60.0, func(st: SchoolSim.State) -> void:
		for i: int in range(st.count()):
			for j: int in range(i + 1, st.count()):
				var r: float = minf(st.repulsion[i], st.repulsion[j])
				closest[0] = minf(closest[0], st.positions[i].distance_to(st.positions[j]) / r))
	expect(closest[0] > 0.25, "closest pair %f of repulsion radius, want > 0.25" % closest[0])


func test_front_fish_changes() -> void:
	var s: SchoolSim.State = SchoolSim.make_state(t)
	var changes: Array[int] = [0, SchoolSim.front_fish(s)]
	_run(s, 60.0, func(st: SchoolSim.State) -> void:
		var f: int = SchoolSim.front_fish(st)
		if f != changes[1]:
			changes[0] += 1
			changes[1] = f)
	expect(changes[0] >= 3, "front fish changed %d times, want >= 3" % changes[0])


func test_deterministic() -> void:
	var a: SchoolSim.State = SchoolSim.make_state(t)
	var b: SchoolSim.State = SchoolSim.make_state(t)
	_run(a, 10.0)
	_run(b, 10.0)
	expect(a.positions == b.positions, "same seed, same positions")
	expect(a.velocities == b.velocities, "same seed, same velocities")
	t.seed_value = t.seed_value + 1
	var c: SchoolSim.State = SchoolSim.make_state(t)
	_run(c, 10.0)
	expect(a.positions != c.positions, "different seed differs")


func test_speed_and_force_limits() -> void:
	var s: SchoolSim.State = SchoolSim.make_state(t)
	var prev: Array = [s.velocities.duplicate()]
	var bad: Array[String] = []
	_run(s, 60.0, func(st: SchoolSim.State) -> void:
		var pv: PackedVector3Array = prev[0]
		for i: int in range(st.count()):
			var sp: float = st.velocities[i].length()
			if sp > t.max_speed + 0.0001 or sp < t.min_speed - 0.0001:
				bad.append("speed %f" % sp)
			var dv: float = (st.velocities[i] - pv[i]).length()
			if dv > t.max_force * DT + 0.002:
				bad.append("dv %f" % dv)
		prev[0] = st.velocities.duplicate())
	expect(bad.is_empty(), "limit violations: %s" % str(bad.slice(0, 3)))


func test_fixed_step_independent_of_slicing() -> void:
	var total: float = 10.01
	var results: Array[int] = []
	for slice_dt: float in [1.0 / 60.0, 1.0 / 144.0, 0.0333, 0.1, 0.007]:
		var acc: float = 0.0
		var steps: int = 0
		var left: float = total
		while left > 1e-9:
			var d: float = minf(slice_dt, left)
			left -= d
			var r: Dictionary = SchoolSim.advance(acc, d)
			steps += int(r["steps"])
			acc = float(r["accum"])
			var alpha: float = float(r["alpha"])
			expect(alpha >= 0.0 and alpha < 1.0, "alpha %f in [0,1)" % alpha)
		results.append(steps)
	for r: int in results:
		expect_eq(r, 300, "steps for 10.01 s at 30 Hz")


func test_guide_noise_varies_between_laps() -> void:
	var s: SchoolSim.State = SchoolSim.make_state(t)
	var lap1: Array[Vector3] = []
	var lap2: Array[Vector3] = []
	var worst_r: float = 0.0
	var worst_h: float = 0.0
	var lap: int = 0
	for i: int in range(int(round(200.0 / DT))):
		SchoolSim.step(s, t, DT)
		var r: float = SchoolSim.guide_radius(s, t)
		worst_r = maxf(worst_r, absf(r - t.circle_radius))
		worst_h = maxf(worst_h, absf(SchoolSim.guide_height(s, t) - t.circle_height))
		lap = int(s.guide_angle / TAU)
		# Sample the guide radius when it passes each quarter of a lap.
		var q: int = int(fposmod(s.guide_angle, TAU) / (PI * 0.5))
		if lap == 0 and q == 1 and lap1.is_empty():
			lap1.append(SchoolSim.guide_position(s, t))
		if lap == 1 and q == 1 and lap2.is_empty():
			lap2.append(SchoolSim.guide_position(s, t))
	expect(not lap1.is_empty() and not lap2.is_empty(), "two laps sampled")
	expect(lap1[0].distance_to(lap2[0]) > 0.1, "lap 2 differs from lap 1")
	expect(worst_r <= t.radius_noise_amplitude + 0.0001, "radius within amplitude")
	expect(worst_h <= t.height_noise_amplitude + 0.0001, "height within amplitude")
	expect(worst_r > 0.5, "radius noise actually moves, got %f" % worst_r)
