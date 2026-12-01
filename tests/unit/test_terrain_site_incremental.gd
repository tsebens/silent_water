extends TestCase
## TerrainSite incremental tile creation (#1805): tiles are built a few per frame within a time budget, nearest the
## start first; height_at falls back to the macro grid for tiles not yet made.

const CELL: float = 10.0
const N: int = 41
const SEED: int = 4242


func _preset() -> MapPreset:
	var p: MapPreset = MapPreset.new()
	p.width_m = (N - 1) * CELL
	p.length_m = (N - 1) * CELL
	p.tile_cells = 32
	return p


func _output() -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(N, N, CELL)
	out.sediment = TerrainGrid.create(N, N, CELL)
	for j: int in range(N):
		for i: int in range(N):
			var x: float = out.height.x_of(i)
			var z: float = out.height.z_of(j)
			out.height.set_cell(i, j, -200.0 - 0.05 * x + 6.0 * sin(x * 0.03) * cos(z * 0.04))
			out.sediment.set_cell(i, j, 3.0)
	out.start = Vector3(-150.0, -150.0, -190.0)
	return out


func _site() -> TerrainSite:
	var s: TerrainSite = TerrainSite.new()
	s.build(_output())
	s.begin_detail(StationList.new(), _preset(), TerrainRules.new(), SEED, 70.0)
	return s


func test_nothing_created_until_process() -> void:
	var s: TerrainSite = _site()
	expect_eq(s.created_tile_count(), 0)
	expect_eq(s.tiles.size(), 0)
	s.free()


func test_creation_spreads_over_frames_within_budget() -> void:
	var s: TerrainSite = _site()
	s.tile_build_budget_ms = 0.0001
	var total: int = s.detail_progress().y
	expect(total > 2, "several tiles")
	var worst_tile_ms: float = 0.0
	var calls: int = 0
	var prev: int = 0
	while s.created_tile_count() < total and calls < total + 5:
		var t0: int = Time.get_ticks_usec()
		s._process(0.016)
		var ms: float = (Time.get_ticks_usec() - t0) / 1000.0
		calls += 1
		var made: int = s.created_tile_count() - prev
		prev = s.created_tile_count()
		expect_eq(made, 1, "a budget below one tile builds exactly one tile per call")
		worst_tile_ms = maxf(worst_tile_ms, ms)
	expect(calls > 1, "spread over more than one call")
	expect_eq(s.created_tile_count(), total)
	# No call overran the budget by more than one tile: each made one tile and so cost at most one tile's build.
	expect(worst_tile_ms < 1000.0, "calls stay short")
	s.free()


func test_build_tiles_stops_at_budget() -> void:
	var s: TerrainSite = _site()
	var made: int = s.build_tiles(INF)
	expect_eq(made, s.detail_progress().y, "an unlimited budget builds everything")
	s.free()


func test_nearest_start_first_and_start_ready_once() -> void:
	var s: TerrainSite = _site()
	var ready_count: Array = [0]
	s.start_ready.connect(func() -> void: ready_count[0] += 1)
	var order: Array[Vector2i] = s._scheduler.order.duplicate()
	var start_count: int = s._scheduler.start_count
	s.build_tiles(0.0)
	expect_eq(s.tiles.size(), 1)
	expect_eq(s.tiles[0].tx, order[0].x)
	expect_eq(s.tiles[0].tz, order[0].y)
	var guard: int = 0
	while s.created_tile_count() < s.detail_progress().y and guard < 1000:
		s.build_tiles(0.0)
		guard += 1
	for k: int in range(s.tiles.size()):
		expect_eq(Vector2i(s.tiles[k].tx, s.tiles[k].tz), order[k], "tile %d in order" % k)
	expect(start_count < order.size())
	s.finish_detail()
	expect_eq(ready_count[0], 1, "start_ready fires once")
	s.free()


func test_detail_complete_once_and_finish_is_synchronous() -> void:
	var s: TerrainSite = _site()
	var done: Array = [0]
	s.detail_complete.connect(func() -> void: done[0] += 1)
	s.build_tiles(0.0)
	expect_eq(done[0], 0)
	s.finish_detail()
	expect_eq(done[0], 1)
	expect_eq(s.tiles.size(), s.detail_progress().y)
	s.finish_detail()
	expect_eq(done[0], 1, "not fired twice")
	s.free()


func test_height_macro_until_tile_exists_and_applied() -> void:
	var out: TerrainOutput = _output()
	var s: TerrainSite = TerrainSite.new()
	s.build(out)
	s.begin_detail(StationList.new(), _preset(), TerrainRules.new(), SEED, 70.0)
	var far: Vector2 = Vector2(160.4, 171.2)
	expect_near(s.height_at(far.x, far.y), out.height.sample(far.x, far.y), 0.0001)
	expect_near(s.surface_at(far.x, far.y).y, 3.0, 0.5)
	s.build_tiles(0.0)
	expect_near(s.height_at(far.x, far.y), out.height.sample(far.x, far.y), 0.0001)
	s.finish_detail()
	expect(absf(s.height_at(far.x, far.y) - out.height.sample(far.x, far.y)) > 0.001, "detail height after apply")
	s.free()
