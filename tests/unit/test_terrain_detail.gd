extends TestCase
## TerrainDetailTile (stage 8): determinism, seams, order independence, pads and cost. A constructed 400 m map
## (a sloping shelf, a rocky scarp, some bumps) stands in for the generator's output.

const CELL: float = 10.0
const N: int = 41
const SEED: int = 4242


func _preset() -> MapPreset:
	var p: MapPreset = MapPreset.new()
	p.width_m = (N - 1) * CELL
	p.length_m = (N - 1) * CELL
	return p


func _output() -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(N, N, CELL)
	out.sediment = TerrainGrid.create(N, N, CELL)
	for j: int in range(N):
		for i: int in range(N):
			var x: float = out.height.x_of(i)
			var z: float = out.height.z_of(j)
			# A scarp across the middle (steep, rocky), a gentle shelf either side, and swells.
			var y: float = -200.0 - 0.05 * x + 60.0 * smoothstep(-40.0, 40.0, z) + 6.0 * sin(x * 0.03) * cos(z * 0.04)
			out.height.set_cell(i, j, y)
			out.sediment.set_cell(i, j, 0.0 if absf(z) < 60.0 else 3.0)
	return out


func _station(id: StringName, footprint: float, max_relief: float) -> StationEntry:
	var s: StationEntry = StationEntry.new()
	s.id = id
	s.footprint_m = footprint
	s.max_relief_m = max_relief
	return s


func _place(out: TerrainOutput, s: StationEntry, x: float, z: float) -> void:
	var p: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
	p.id = s.id
	p.x = x
	p.z = z
	p.footprint_m = s.footprint_m
	out.placements[s.id] = p


func _list(entries: Array[StationEntry]) -> StationList:
	var l: StationList = StationList.new()
	l.stations = entries
	return l


func _tile(out: TerrainOutput, stations: StationList, tx: int, tz: int, seed_value: int = SEED,
		ctx: TerrainDetailTile.Context = null) -> TerrainDetailTile.Tile:
	return TerrainDetailTile.build(out, stations, _preset(), TerrainRules.new(), tx, tz, seed_value, ctx)


func _max_diff(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var m: float = 0.0
	for k: int in range(a.size()):
		m = maxf(m, absf(a[k] - b[k]))
	return m


func test_the_tile_is_deterministic_per_seed() -> void:
	var out: TerrainOutput = _output()
	var none: StationList = _list([])
	var a: TerrainDetailTile.Tile = _tile(out, none, 1, 1)
	var b: TerrainDetailTile.Tile = _tile(out, none, 1, 1)
	expect_eq(a.height, b.height, "same tile and seed give the same heights")
	expect_eq(a.boulders, b.boulders, "and the same boulders")
	var c: TerrainDetailTile.Tile = _tile(out, none, 1, 1, SEED + 1)
	expect(_max_diff(a.height, c.height) > 0.1, "another seed gives other detail")
	expect_eq(a.n, 65, "a tile is 64 cells, 65 vertices a side")


func test_the_tile_adds_detail_to_the_macro_ground() -> void:
	var out: TerrainOutput = _output()
	var t: TerrainDetailTile.Tile = _tile(out, _list([]), 1, 1)
	var worst: float = 0.0
	var rough: float = 0.0
	for j: int in range(1, t.n - 1):
		for i: int in range(1, t.n - 1):
			var x: float = t.origin.x + i * t.cell_m
			var z: float = t.origin.y + j * t.cell_m
			worst = maxf(worst, absf(t.get_height(i, j) - out.height.sample(x, z)))
			rough = maxf(rough, absf(t.get_height(i + 1, j) - 2.0 * t.get_height(i, j) + t.get_height(i - 1, j)))
	expect(worst > 0.5, "detail moves the ground off the bilinear macro surface (%.2f m)" % worst)
	expect(worst < 30.0, "but stays near it (%.2f m)" % worst)
	expect(rough > 0.01, "the surface is not a smooth ramp")


func test_adjacent_tiles_agree_on_a_shared_edge() -> void:
	var out: TerrainOutput = _output()
	var s: StationEntry = _station(&"a", 24.0, 50.0)
	_place(out, s, -64.0, -20.0)
	var list: StationList = _list([s])
	var ctx: TerrainDetailTile.Context = TerrainDetailTile.prepare(out, list, _preset(), TerrainRules.new())
	var l: TerrainDetailTile.Tile = _tile(out, list, 1, 1, SEED, ctx)
	var r: TerrainDetailTile.Tile = _tile(out, list, 2, 1, SEED, ctx)
	var u: TerrainDetailTile.Tile = _tile(out, list, 1, 2, SEED, ctx)
	var worst: float = 0.0
	for k: int in range(l.n):
		worst = maxf(worst, absf(l.get_height(l.n - 1, k) - r.get_height(0, k)))
		worst = maxf(worst, absf(l.get_height(k, l.n - 1) - u.get_height(k, 0)))
	expect(worst <= 0.01, "shared edge heights differ by %.4f m, over the 1 cm limit" % worst)


func test_a_tile_does_not_depend_on_build_order() -> void:
	var out: TerrainOutput = _output()
	var s: StationEntry = _station(&"a", 30.0, 50.0)
	_place(out, s, 0.0, 0.0)
	var list: StationList = _list([s])
	var alone: TerrainDetailTile.Tile = _tile(out, list, 2, 1)
	var ctx: TerrainDetailTile.Context = TerrainDetailTile.prepare(out, list, _preset(), TerrainRules.new())
	_tile(out, list, 1, 1, SEED, ctx)
	_tile(out, list, 2, 2, SEED, ctx)
	var after: TerrainDetailTile.Tile = _tile(out, list, 2, 1, SEED, ctx)
	expect_eq(alone.height, after.height, "heights equal after neighbours were built")
	expect_eq(alone.rock, after.rock, "rock equal")
	expect_eq(alone.boulders, after.boulders, "boulders equal")


func test_a_pad_is_level_and_reports_the_level_it_used() -> void:
	var out: TerrainOutput = _output()
	var s: StationEntry = _station(&"a", 24.0, 60.0)
	# On a tile seam, so two tiles share the pad.
	var seam: float = TerrainDetailTile.tile_origin(_preset(), 2, 1).x
	_place(out, s, seam, -20.0)
	var list: StationList = _list([s])
	var ctx: TerrainDetailTile.Context = TerrainDetailTile.prepare(out, list, _preset(), TerrainRules.new())
	var levels: Array[float] = []
	for tx: int in [1, 2]:
		var t: TerrainDetailTile.Tile = _tile(out, list, tx, 1, SEED, ctx)
		var rep: TerrainDetailTile.PadReport = t.pad(&"a")
		expect(rep != null, "tile %d reports the pad" % tx)
		if rep == null:
			continue
		levels.append(rep.level)
		var lo: float = INF
		var hi: float = -INF
		var count: int = 0
		for j: int in range(t.n):
			for i: int in range(t.n):
				var x: float = t.origin.x + i * t.cell_m
				var z: float = t.origin.y + j * t.cell_m
				if Vector2(x - seam, z + 20.0).length() <= 24.0:
					lo = minf(lo, t.get_height(i, j))
					hi = maxf(hi, t.get_height(i, j))
					count += 1
		expect(count > 0, "tile %d holds part of the footprint" % tx)
		expect(hi - lo <= s.max_relief_m, "footprint relief %.3f m within the station's %.1f m" % [hi - lo, s.max_relief_m])
		expect(absf(lo - rep.level) <= 0.001 and absf(hi - rep.level) <= 0.001, "every footprint cell is at the recorded level %.2f" % rep.level)
		expect(rep.cut_m3 + rep.fill_m3 > 0.0, "cut and fill are reported")
	expect_eq(levels.size(), 2, "both tiles")
	if levels.size() == 2:
		expect_near(levels[0], levels[1], 0.0001, "both tiles used the same level")


func test_a_pad_over_too_much_relief_is_reported() -> void:
	var out: TerrainOutput = _output()
	var tight: StationEntry = _station(&"tight", 40.0, 0.2)
	var loose: StationEntry = _station(&"loose", 40.0, 80.0)
	_place(out, tight, -50.0, 0.0)
	_place(out, loose, 50.0, 0.0)
	var list: StationList = _list([tight, loose])
	var found: int = 0
	for tx: int in range(4):
		for tz: int in range(4):
			var t: TerrainDetailTile.Tile = _tile(out, list, tx, tz)
			var a: TerrainDetailTile.PadReport = t.pad(&"tight")
			var b: TerrainDetailTile.PadReport = t.pad(&"loose")
			if a != null:
				found += 1
				expect(a.exceeds_relief, "40 m footprint on rough ground exceeds 0.2 m (relief %.2f)" % a.relief_m)
				expect(a.relief_m > 0.2, "the relief is reported")
			if b != null:
				expect(not b.exceeds_relief, "an 80 m allowance is not exceeded (relief %.2f)" % b.relief_m)
	expect(found > 0, "the pad was found in a tile")


func test_tile_cost_is_logged_and_under_budget() -> void:
	var out: TerrainOutput = _output()
	var s: StationEntry = _station(&"a", 20.0, 20.0)
	_place(out, s, -64.0, 64.0)
	var list: StationList = _list([s])
	var ctx: TerrainDetailTile.Context = TerrainDetailTile.prepare(out, list, _preset(), TerrainRules.new())
	var best: int = 1 << 30
	var pad_best: int = 1 << 30
	for r: int in range(3):
		best = mini(best, _tile(out, list, 2, 2, SEED + r, ctx).elapsed_us)
		pad_best = mini(pad_best, _tile(out, list, 1, 2, SEED + r, ctx).elapsed_us)
	print("terrain detail: one tile %.1f ms, one with a pad %.1f ms, context %d ms" % [best / 1000.0, pad_best / 1000.0, ctx.prepare_ms])
	expect(best < 60000, "a tile takes %.1f ms, over 60 ms" % (best / 1000.0))
	expect(pad_best < 60000, "a tile with a pad takes %.1f ms, over 60 ms" % (pad_best / 1000.0))
