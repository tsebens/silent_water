extends TestCase
## Line routing and route markers on synthetic grids.

const N: int = 41


func _flat() -> TerrainGrid:
	return TerrainGrid.create(N, N, 10.0, -100.0)


func _router(h: TerrainGrid, chasm: TerrainGrid = null, cliff: TerrainGrid = null) -> LineRouter:
	return LineRouter.new(h, chasm, cliff, NetworkTuning.new())


func _dev_from_chord(pl: PackedVector3Array, a: Vector2, b: Vector2) -> float:
	var worst: float = 0.0
	for p: Vector3 in pl:
		var c: Vector2 = Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), a, b)
		worst = maxf(worst, c.distance_to(Vector2(p.x, p.z)))
	return worst


func test_flat_is_near_straight() -> void:
	var a: Vector2 = Vector2(-180.0, -170.0)
	var b: Vector2 = Vector2(170.0, -60.0)
	var pl: PackedVector3Array = _router(_flat()).route(a, b)
	expect(_dev_from_chord(pl, a, b) < 5.0, "flat route strays %f" % _dev_from_chord(pl, a, b))
	expect_near(Vector2(pl[0].x, pl[0].z).distance_to(a), 0.0)
	expect_near(Vector2(pl[pl.size() - 1].x, pl[pl.size() - 1].z).distance_to(b), 0.0)


func test_ridge_prefers_pass() -> void:
	var h: TerrainGrid = _flat()
	for j: int in range(N):
		h.set_cell(20, j, -20.0 if j != 30 else -95.0)
		h.set_cell(19, j, -60.0 if j != 30 else -98.0)
		h.set_cell(21, j, -60.0 if j != 30 else -98.0)
	var pl: PackedVector3Array = _router(h).route(Vector2(-150.0, 0.0), Vector2(150.0, 0.0))
	var cross_z: float = 0.0
	for k: int in range(1, pl.size()):
		if (pl[k - 1].x < 0.0) != (pl[k].x < 0.0):
			cross_z = pl[k].z
	expect(absf(cross_z - h.z_of(30)) < 25.0, "crossed at z=%f, pass at %f" % [cross_z, h.z_of(30)])


func test_chasm_crossed_at_narrowest() -> void:
	var h: TerrainGrid = _flat()
	var chasm: TerrainGrid = TerrainGrid.create(N, N, 10.0, 50.0)
	for j: int in range(N):
		var half: int = 1 if j == 8 else 4
		for i: int in range(20 - half, 20 + half + 1):
			chasm.set_cell(i, j, 0.0)
	var pl: PackedVector3Array = _router(h, chasm).route(Vector2(-150.0, 0.0), Vector2(150.0, 0.0))
	var cross_z: float = 0.0
	for k: int in range(1, pl.size()):
		if (pl[k - 1].x < 0.0) != (pl[k].x < 0.0):
			cross_z = pl[k].z
	expect(absf(cross_z - h.z_of(8)) < 15.0, "crossed at z=%f, narrowest at %f" % [cross_z, h.z_of(8)])


func test_route_always_returned_on_steep_terrain() -> void:
	var h: TerrainGrid = _flat()
	var chasm: TerrainGrid = TerrainGrid.create(N, N, 10.0, 0.0)
	var cliff: TerrainGrid = TerrainGrid.create(N, N, 10.0, 0.0)
	for k: int in range(h.size()):
		h.data[k] = (k % 2) * 80.0
	var pl: PackedVector3Array = _router(h, chasm, cliff).route(Vector2(-200.0, -200.0), Vector2(200.0, 200.0))
	expect(pl.size() >= 2, "no route")
	expect_near(Vector2(pl[pl.size() - 1].x, pl[pl.size() - 1].z).distance_to(Vector2(200.0, 200.0)), 0.0)
	var same: PackedVector3Array = _router(h).route(Vector2(30.0, 30.0), Vector2(30.0, 30.0))
	expect(same.size() >= 1, "degenerate route empty")


func test_markers_spacing_and_on_polyline() -> void:
	var a: Vector2 = Vector2(-180.0, -100.0)
	var b: Vector2 = Vector2(170.0, 120.0)
	var r: LineRouter = _router(_flat())
	var pl: PackedVector3Array = r.route(a, b)
	var ms: PackedVector3Array = r.markers_for(pl)
	expect(ms.size() >= 5, "too few markers: %d" % ms.size())
	var total: float = RouteSmoothing.length(pl)
	expect(absf(total / (ms.size() + 1) - 50.0) < 10.0, "gap %f" % (total / (ms.size() + 1)))
	for m: Vector3 in ms:
		var best: float = INF
		for k: int in range(1, pl.size()):
			var c: Vector3 = Geometry3D.get_closest_point_to_segment(m, pl[k - 1], pl[k])
			best = minf(best, c.distance_to(m))
		expect(best < 0.01, "marker off the line by %f" % best)


func test_deterministic() -> void:
	var h: TerrainGrid = _flat()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	for k: int in range(h.size()):
		h.data[k] = rng.randf_range(-120.0, -80.0)
	var a: PackedVector3Array = _router(h).route(Vector2(-150.0, -90.0), Vector2(140.0, 100.0))
	var b: PackedVector3Array = _router(h).route(Vector2(-150.0, -90.0), Vector2(140.0, 100.0))
	expect(var_to_str(a) == var_to_str(b), "routes differ")


func _climb_total(pl: PackedVector3Array) -> float:
	var t: float = 0.0
	for k: int in range(1, pl.size()):
		t += absf(pl[k].y - pl[k - 1].y)
	return t


func test_goes_round_hill() -> void:
	var h: TerrainGrid = _flat()
	var peak: float = 60.0
	for j: int in range(N):
		for i: int in range(N):
			var d2: float = pow(h.x_of(i), 2.0) + pow(h.z_of(j), 2.0)
			h.set_cell(i, j, -100.0 + peak * exp(-d2 / 3200.0))
	var a: Vector2 = Vector2(-150.0, 0.0)
	var b: Vector2 = Vector2(150.0, 0.0)
	var pl: PackedVector3Array = _router(h).route(a, b)
	var top: float = -INF
	for p: Vector3 in pl:
		top = maxf(top, p.y)
	expect(top < -100.0 + peak * 0.25, "route climbs to %f of a %f hill" % [top + 100.0, peak])
	expect(RouteSmoothing.length(pl) < a.distance_to(b) * 1.5, "detour %f for %f straight" % [RouteSmoothing.length(pl), a.distance_to(b)])


func test_uniform_slope_stays_level() -> void:
	var h: TerrainGrid = _flat()
	for j: int in range(N):
		for i: int in range(N):
			h.set_cell(i, j, -100.0 + 0.2 * (h.x_of(i) - h.z_of(j)))
	var pl: PackedVector3Array = _router(h).route(Vector2(-100.0, -100.0), Vector2(100.0, 100.0))
	for p: Vector3 in pl:
		expect(absf(p.y + 100.0) < 6.0, "left the depth band: %f" % (p.y + 100.0))


func test_different_depths_climb_is_monotonic() -> void:
	var h: TerrainGrid = _flat()
	for j: int in range(N):
		for i: int in range(N):
			h.set_cell(i, j, -100.0 + 0.2 * h.x_of(i))
	var pl: PackedVector3Array = _router(h).route(Vector2(-150.0, 0.0), Vector2(150.0, 0.0))
	for k: int in range(1, pl.size()):
		expect(pl[k].y >= pl[k - 1].y - 0.5, "descends at point %d: %f to %f" % [k, pl[k - 1].y, pl[k].y])


func test_segment_cost_counts_narrow_rise() -> void:
	var h: TerrainGrid = _flat()
	for j: int in range(12, 29):
		h.set_cell(20, j, -70.0)
	var r: LineRouter = _router(h)
	var t: NetworkTuning = NetworkTuning.new()
	var a: Vector2 = Vector2(-100.0, 0.0)
	var b: Vector2 = Vector2(100.0, 0.0)
	var over: float = r._segment_cost(a, b)
	expect(over >= 200.0 + (t.slope_cost + t.height_change_cost) * 60.0 * 0.99, "rise missing from cost: %f" % over)
	var via: Vector2 = Vector2(0.0, -120.0)
	var pts: PackedVector2Array = PackedVector2Array([a, via, b])
	var cum: PackedFloat64Array = PackedFloat64Array([0.0, r._segment_cost(a, via), r._segment_cost(a, via) + r._segment_cost(via, b)])
	var kept: PackedVector2Array = RouteSmoothing.shortcut(pts, cum, r._segment_cost, LineRouter.SHORTCUT_SLACK)
	expect_eq(kept.size(), 3)


## Nearest distance (m) in plan from [param p] to [param pl].
func _gap(p: Vector2, pl: PackedVector3Array) -> float:
	var best: float = INF
	for k: int in range(pl.size() - 1):
		var c: Vector2 = Geometry2D.get_closest_point_to_segment(p, Vector2(pl[k].x, pl[k].z), Vector2(pl[k + 1].x, pl[k + 1].z))
		best = minf(best, c.distance_to(p))
	return best


func test_a_second_cable_keeps_off_one_already_laid() -> void:
	# Two cables between the same two far-apart places: the second does not lie along the first away from its ends.
	var r: LineRouter = _router(_flat())
	var a: Vector2 = Vector2(-150.0, 0.0)
	var b: Vector2 = Vector2(150.0, 0.0)
	var first: PackedVector3Array = r.route(a, b)
	r.occupy(first)
	var second: PackedVector3Array = r.route(a + Vector2(0.0, 2.0), b + Vector2(0.0, 2.0))
	var widest: float = 0.0
	for p: Vector3 in second:
		widest = maxf(widest, _gap(Vector2(p.x, p.z), first))
	expect(widest >= 5.0, "second cable strays at most %.1f m from the first" % widest)
	# A router with nothing laid runs the same cable straight along the first.
	var lone: PackedVector3Array = _router(_flat()).route(a + Vector2(0.0, 2.0), b + Vector2(0.0, 2.0))
	expect(_dev_from_chord(lone, a + Vector2(0.0, 2.0), b + Vector2(0.0, 2.0)) < 5.0)


func test_cables_from_one_end_cell_start_side_by_side() -> void:
	# Two ends a metre and a half apart in one cell, both bound the same way: near the start their cell paths keep
	# the ends' offset, fading out, rather than both passing through the same cell centres.
	var r: LineRouter = _router(_flat())
	var b: Vector2 = Vector2(150.0, 0.0)
	var p: PackedVector2Array = r.route_stages(Vector2(-151.0, -0.75), b)[&"raw"]
	var q: PackedVector2Array = r.route_stages(Vector2(-151.0, 0.75), b)[&"raw"]
	expect(p.size() > 4 and p.size() == q.size())
	expect(p[1].distance_to(q[1]) > 0.75, "second points %.2f m apart" % p[1].distance_to(q[1]))
	expect(p[1].distance_to(q[1]) < 1.5)
	expect_near(p[p.size() - 4].distance_to(q[q.size() - 4]), 0.0)
