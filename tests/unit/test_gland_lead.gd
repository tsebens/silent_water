extends TestCase
## The gland lead on synthetic ground and explicit gland frames.

const N: int = 61


func _flat(h: float = -50.0) -> TerrainGrid:
	return TerrainGrid.create(N, N, 10.0, h)


func _lead(h: TerrainGrid, axis: Vector2, start: Vector2, heading: Vector2, exit_h: float = -45.0) -> PackedVector3Array:
	return GlandLead.build(Vector3(0.0, exit_h, 0.0), axis, start, heading, h, NetworkTuning.new())


func _plan(pl: PackedVector3Array, i: int) -> Vector2:
	return Vector2(pl[i].x, pl[i].z)


func test_tuning_defaults_valid() -> void:
	var t: NetworkTuning = NetworkTuning.new()
	expect(t.gland_exit_m >= 0.0 and t.min_bend_radius_m > 0.0 and t.drape_distance_m > 0.0, "defaults")
	expect(t.is_valid(), "defaults are valid")
	t.min_bend_radius_m = 0.0
	expect(not t.is_valid(), "zero bend radius rejected")
	t = NetworkTuning.new()
	t.drape_distance_m = -1.0
	expect(not t.is_valid(), "negative drape rejected")
	t = NetworkTuning.new()
	t.gland_exit_m = -1.0
	expect(not t.is_valid(), "negative exit rejected")


func test_first_segment_follows_axis_in_all_quadrants() -> void:
	for deg: float in [30.0, 120.0, 210.0, 300.0]:
		var axis: Vector2 = Vector2.from_angle(deg_to_rad(deg))
		var pl: PackedVector3Array = _lead(_flat(), axis, Vector2(25.0, 30.0), Vector2(1.0, 0.3))
		var first: Vector2 = (_plan(pl, 1) - _plan(pl, 0)).normalized()
		expect(rad_to_deg(first.angle_to(axis)) < 1.0, "first segment off axis at %f" % deg)


func test_ends_at_route_start_and_heading() -> void:
	var start: Vector2 = Vector2(30.0, -20.0)
	var heading: Vector2 = Vector2(0.0, -1.0)
	var pl: PackedVector3Array = _lead(_flat(), Vector2(1.0, 0.0), start, heading)
	var last: int = pl.size() - 1
	expect_near(_plan(pl, last).distance_to(start), 0.0, 0.01)
	var d: Vector2 = (_plan(pl, last) - _plan(pl, last - 1)).normalized()
	expect(rad_to_deg(d.angle_to(heading)) < 3.0, "end heading off by %f" % rad_to_deg(d.angle_to(heading)))


func test_curvature_within_bend_radius_including_u_turn() -> void:
	var limit: float = 1.0 / NetworkTuning.new().min_bend_radius_m
	var cases: Array[Array] = [
		[Vector2(1.0, 0.0), Vector2(30.0, 10.0), Vector2(1.0, 0.0)],
		[Vector2(1.0, 0.0), Vector2(20.0, 5.0), Vector2(-1.0, 0.0)],
		[Vector2(1.0, 0.0), Vector2(4.0, 0.0), Vector2(-1.0, 0.0)],
		[Vector2(0.0, 1.0), Vector2(-15.0, 15.0), Vector2(0.0, -1.0)],
	]
	for c: Array in cases:
		var pl: PackedVector3Array = _lead(_flat(), c[0], c[1], c[2])
		var worst: float = 0.0
		for i: int in range(1, pl.size() - 1):
			worst = maxf(worst, GlandLead.curvature_at(_plan(pl, i - 1), _plan(pl, i), _plan(pl, i + 1)))
		expect(worst <= limit + 0.0001, "curvature %f over %f for %s" % [worst, limit, str(c)])
		expect_near(_plan(pl, pl.size() - 1).distance_to(c[1]), 0.0, 0.01)


func test_sag_reaches_ground_and_never_rises() -> void:
	var t: NetworkTuning = NetworkTuning.new()
	var g: TerrainGrid = _flat()
	var pl: PackedVector3Array = _lead(g, Vector2(1.0, 0.0), Vector2(40.0, 10.0), Vector2(1.0, 0.0))
	var run: float = 0.0
	var met: bool = false
	for i: int in range(pl.size()):
		if i > 0:
			run += _plan(pl, i - 1).distance_to(_plan(pl, i))
			if not met:
				expect(pl[i].y <= pl[i - 1].y + 0.00001, "rose at %d" % i)
		expect(pl[i].y <= -45.0 + 0.00001, "above exit height")
		if not met and absf(pl[i].y - g.sample(pl[i].x, pl[i].z)) < 0.00001:
			met = true
			expect(run <= t.drape_distance_m + 0.001, "met ground at %f" % run)
	expect(met, "never met ground")
	# Steepest near the gland.
	var early: float = pl[0].y - pl[2].y
	var late: float = pl[8].y - pl[10].y
	expect(early >= late, "sag not steepest at the gland")


func test_follows_rising_ground() -> void:
	var g: TerrainGrid = _flat(-50.0)
	for i: int in range(N):
		for j: int in range(N):
			g.set_cell(i, j, -50.0 + 0.2 * float(i))
	var pl: PackedVector3Array = _lead(g, Vector2(1.0, 0.0), Vector2(40.0, 0.0), Vector2(1.0, 0.0), -49.0)
	for p: Vector3 in pl:
		expect(p.y >= g.sample(p.x, p.z) - 0.00001, "below ground at %f" % p.x)
	var last: Vector3 = pl[pl.size() - 1]
	expect_near(last.y, g.sample(last.x, last.z), 0.0001)


func test_deterministic() -> void:
	var a: PackedVector3Array = _lead(_flat(), Vector2(0.3, -0.9), Vector2(20.0, 12.0), Vector2(-1.0, 0.2))
	var b: PackedVector3Array = _lead(_flat(), Vector2(0.3, -0.9), Vector2(20.0, 12.0), Vector2(-1.0, 0.2))
	expect_eq(a.size(), b.size())
	for i: int in range(a.size()):
		expect(a[i] == b[i], "differs at %d" % i)


func test_lead_length_stays_bounded_when_bend_unreachable() -> void:
	# Opposed headings with a near start: the bend limit cannot be met cheaply, the lead must not loop to kilometres.
	var cases: Array = [
		[Vector2(1.0, 0.0), Vector2(6.0, 1.0), Vector2(1.0, 0.0)],
		[Vector2(1.0, 0.0), Vector2(3.0, 0.5), Vector2(-1.0, 0.0)],
		[Vector2(1.0, 0.0), Vector2(-8.0, 0.0), Vector2(1.0, 0.0)],
	]
	for c: Array in cases:
		var pl: PackedVector3Array = _lead(_flat(), c[0], c[1], c[2])
		var run: float = 0.0
		for i: int in range(1, pl.size()):
			run += _plan(pl, i - 1).distance_to(_plan(pl, i))
		expect(run < 400.0, "lead length %f for %s" % [run, str(c)])
