extends TestCase
## TerrainSite background detail fill: macro height until a tile finishes, detail after; start-ready ordering;
## nearest-first release; determinism across two sites. A constructed 400 m map stands in for the generator.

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


func _site(out: TerrainOutput) -> TerrainSite:
	var s: TerrainSite = TerrainSite.new()
	s.build(out)
	s.begin_detail(StationList.new(), _preset(), TerrainRules.new(), SEED, 70.0)
	return s


func test_macro_until_finished_then_detail() -> void:
	var out: TerrainOutput = _output()
	var s: TerrainSite = _site(out)
	# Sample points away from a macro cell centre, where detail noise shows.
	var pts: Array[Vector2] = [Vector2(-123.3, -87.7), Vector2(51.9, 130.1), Vector2(160.4, -171.2)]
	# Fresh from begin_detail nothing is released (poll is never called), so every tile is macro.
	for p: Vector2 in pts:
		expect_near(s.height_at(p.x, p.y), out.height.sample(p.x, p.y), 0.0001)
	s.finish_detail()
	var changed: int = 0
	for p: Vector2 in pts:
		if absf(s.height_at(p.x, p.y) - out.height.sample(p.x, p.y)) > 0.01:
			changed += 1
	expect(changed >= 2, "detail height differs from macro after finishing")
	s.free()


func test_start_ready_before_rest_and_nearest_first() -> void:
	var out: TerrainOutput = _output()
	var sch: TerrainTileScheduler = TerrainTileScheduler.new(out, StationList.new(), _preset(), TerrainRules.new(),
			SEED, 70.0)
	expect(sch.tile_total() > 1, "several tiles")
	expect(sch.start_count >= 1 and sch.start_count < sch.tile_total(), "start area is a strict prefix")
	var log: Array = []
	sch.tile_finished.connect(func(tx: int, tz: int, _t: TerrainDetailTile.Tile) -> void: log.append(Vector2i(tx, tz)))
	sch.start_ready.connect(func() -> void: log.append(&"ready"))
	sch.begin()
	sch.wait_all()
	expect(sch.is_done())
	expect_eq(log.size(), sch.tile_total() + 1)
	expect_eq(log[sch.start_count], &"ready", "ready right after the last start-area tile")
	var tiles: Array = log.filter(func(e: Variant) -> bool: return e is Vector2i)
	expect_eq(tiles.size(), sch.order.size())
	var prev: float = -1.0
	var start: Vector2 = Vector2(out.start.x, out.start.y)
	var span: float = 32 * 2.0
	for i: int in range(tiles.size()):
		expect_eq(tiles[i], sch.order[i])
		var t: Vector2i = tiles[i]
		var o: Vector2 = TerrainDetailTile.tile_origin(_preset(), t.x, t.y)
		var dx: float = maxf(maxf(o.x - start.x, start.x - (o.x + span)), 0.0)
		var dz: float = maxf(maxf(o.y - start.y, start.y - (o.y + span)), 0.0)
		var d: float = sqrt(dx * dx + dz * dz)
		expect(d >= prev, "tile %d no nearer than the one before" % i)
		prev = d


func test_poll_drives_pool_to_completion() -> void:
	var sch: TerrainTileScheduler = TerrainTileScheduler.new(_output(), StationList.new(), _preset(),
			TerrainRules.new(), SEED)
	sch.begin()
	var guard: int = 0
	while not sch.is_done() and guard < 20000:
		sch.poll()
		OS.delay_msec(5)
		guard += 1
	expect(sch.is_done(), "pool ran to completion")
	expect_eq(sch.finished_count(), sch.tile_total())


func test_two_sites_agree() -> void:
	var a: TerrainSite = _site(_output())
	var b: TerrainSite = _site(_output())
	a.finish_detail()
	b.finish_detail()
	var same: bool = true
	for k: int in range(30):
		var x: float = -190.0 + k * 12.9
		var z: float = -180.0 + k * 11.3
		if a.height_at(x, z) != b.height_at(x, z):
			same = false
	expect(same, "height_at identical after completion")
	a.free()
	b.free()


func test_start_ready_signal_on_site() -> void:
	var s: TerrainSite = _site(_output())
	expect(not s.is_start_ready())
	s.finish_detail()
	expect(s.is_start_ready())
	expect_eq(s.detail_progress().x, s.detail_progress().y)
	s.free()
