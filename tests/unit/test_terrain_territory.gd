extends TestCase
## TerrainTerritory (stage 5): the start point and the flooded apex territory. Constructed grids.

const CELL: float = 10.0


func _grid(nx: int, nz: int, f: Callable) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(nx, nz, CELL)
	for j: int in range(nz):
		for i: int in range(nx):
			g.set_cell(i, j, f.call(i, j))
	return g


## A smooth bumpy bowl-and-ridge field with a unique height per cell.
func _terrain(nx: int, nz: int) -> TerrainGrid:
	return _grid(nx, nz, func(i: int, j: int) -> float:
		return -300.0 + 120.0 * sin(i * 0.21) * cos(j * 0.17) + i * 0.4 + j * 0.13)


func _rules(volume: float = 0.35, margin: float = 100.0, passage_m: float = 0.0) -> TerrainRules:
	var r: TerrainRules = TerrainRules.new()
	r.layout.volume_frac = volume
	r.layout.min_passage_m = passage_m
	r.layout.edge_margin_m = margin
	return r


func _connected(mask: PackedByteArray, nx: int, nz: int, from: int) -> bool:
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(nx * nz)
	var stack: PackedInt32Array = PackedInt32Array([from])
	seen[from] = 1
	var reached: int = 0
	while not stack.is_empty():
		var q: int = stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		reached += 1
		for dj: int in range(-1, 2):
			for di: int in range(-1, 2):
				var i: int = q % nx + di
				var j: int = q / nx + dj
				if i < 0 or j < 0 or i >= nx or j >= nz:
					continue
				var r: int = j * nx + i
				if mask[r] != 0 and seen[r] == 0:
					seen[r] = 1
					stack.append(r)
	var total: int = 0
	for b: int in mask:
		total += b
	return reached == total


func test_territory_covers_share_is_connected_and_seeded_deep() -> void:
	var g: TerrainGrid = _terrain(80, 100)
	var sorted: PackedFloat32Array = g.data.duplicate()
	sorted.sort()
	var deep5: float = sorted[int(0.05 * sorted.size())]
	for seed_value: int in range(1, 6):
		var res: TerrainTerritory.Result = TerrainTerritory.run(g, _rules(), seed_value)
		expect_near(res.volume_share, 0.35, 0.001, "the pool holds the configured share of the water")
		var n: int = 0
		for b: int in res.territory:
			n += b
		expect_eq(n, res.cell_count)
		var seed_q: int = res.apex_cell.y * 80 + res.apex_cell.x
		expect_eq(res.territory[seed_q], 1, "the seed is in the territory")
		expect(g.data[seed_q] <= deep5 + 0.01, "seed %d at %.1f m is within the deepest 5%% (%.1f)" % [seed_value, g.data[seed_q], deep5])
		expect(_connected(res.territory, 80, 100, seed_q), "territory is one connected body")
		expect(res.contains(g, res.apex_seed.x, res.apex_seed.y))


func test_flood_fills_a_pit_before_spilling_over_its_rim() -> void:
	# A plain at -100 with a 5 x 5 pit at -200 (25 cells), and a deeper 3 x 3 nook beyond a rim.
	var nx: int = 30
	var nz: int = 30
	var g: TerrainGrid = _grid(nx, nz, func(i: int, j: int) -> float:
		if i >= 5 and i < 10 and j >= 5 and j < 10:
			return -200.0 - (i + j) * 0.01
		return -100.0 + (i + j) * 0.01)
	var seed_q: int = 7 * nx + 7
	var exact: TerrainTerritory.Flood = TerrainTerritory.flood(g, seed_q, 25)
	expect_eq(exact.count, 25)
	for j: int in range(nz):
		for i: int in range(nx):
			var in_pit: bool = i >= 5 and i < 10 and j >= 5 and j < 10
			expect_eq(exact.mask[j * nx + i] != 0, in_pit, "cell (%d, %d): exactly the pit" % [i, j])
	expect(exact.level < -190.0, "the level has not reached the rim")
	var spill: TerrainTerritory.Flood = TerrainTerritory.flood(g, seed_q, 26)
	expect_eq(spill.count, 26)
	expect(spill.level >= -100.5, "the 26th cell is over the rim, level %.1f" % spill.level)
	expect_eq(spill.mask[7 * nx + 7], 1)


func test_flood_does_not_cross_a_ridge_while_lower_ground_is_left() -> void:
	# Two basins split by a high ridge; the flood should take all of the seed's basin before any of the other.
	var nx: int = 41
	var nz: int = 11
	var g: TerrainGrid = _grid(nx, nz, func(i: int, _j: int) -> float:
		return -50.0 if i == 20 else -200.0 - (0.0 if i < 20 else 5.0))
	var basin: int = 20 * nz
	var f: TerrainTerritory.Flood = TerrainTerritory.flood(g, 5 * nx + 2, basin)
	for j: int in range(nz):
		for i: int in range(nx):
			expect_eq(f.mask[j * nx + i] != 0, i < 20, "cell (%d, %d)" % [i, j])


func test_start_is_shallow_and_inside_the_margin() -> void:
	var g: TerrainGrid = _terrain(80, 100)
	var rules: TerrainRules = _rules(0.35, 150.0)
	var margin: int = 15
	var vals: PackedFloat32Array = PackedFloat32Array()
	for j: int in range(margin, 100 - margin):
		for i: int in range(margin, 80 - margin):
			vals.append(g.get_cell(i, j))
	vals.sort()
	var shallow3: float = vals[int(ceil(0.97 * (vals.size() - 1)))] - 0.01
	var starts: Dictionary = {}
	for seed_value: int in range(1, 9):
		var res: TerrainTerritory.Result = TerrainTerritory.run(g, rules, seed_value)
		var c: Vector2i = res.start_cell
		starts[c] = true
		expect(c.x >= margin and c.x < 80 - margin and c.y >= margin and c.y < 100 - margin, "start %s is inside the margin" % c)
		expect(g.get_cell(c.x, c.y) >= shallow3, "start at %.1f m is among the shallowest 3%% (%.1f)" % [g.get_cell(c.x, c.y), shallow3])
		expect_near(res.start.z, g.get_cell(c.x, c.y), 0.001)
	expect(starts.size() > 1, "the start varies with the seed")


func test_deterministic_per_seed_and_reports() -> void:
	var g: TerrainGrid = _terrain(60, 70)
	var a: TerrainTerritory.Result = TerrainTerritory.run(g, _rules(), 4)
	var b: TerrainTerritory.Result = TerrainTerritory.run(g, _rules(), 4)
	expect_eq(a.territory, b.territory)
	expect_eq(a.start_cell, b.start_cell)
	expect_eq(a.apex_cell, b.apex_cell)
	expect(a.log.size() >= 3, "log lines")
	expect(a.elapsed_ms >= 0)
	var c: TerrainTerritory.Result = TerrainTerritory.run(g, _rules(), 5)
	expect(c.apex_cell != a.apex_cell or c.start_cell != a.start_cell, "a different seed picks different cells")


## Two bowls (cells 5..19 and 40..54, floor -200) on a -50 plain, joined along row 15 by a channel of [param width]
## rows at -150.
func _two_bowls(width: int) -> TerrainGrid:
	return _grid(60, 31, func(i: int, j: int) -> float:
		var in_a: bool = i >= 5 and i < 20 and j >= 8 and j < 23
		var in_b: bool = i >= 40 and i < 55 and j >= 8 and j < 23
		if in_a or in_b:
			return -200.0 - 0.01 * i
		var half: int = width / 2
		if i >= 20 and i < 40 and absi(j - 15) <= half:
			return -150.0 - 0.01 * i
		return -50.0)


func _seed_a(nx: int) -> int:
	return 15 * nx + 12


func _target_for(g: TerrainGrid, frac: float) -> float:
	return frac * TerrainTerritory.water_volume(g)


func _row_runs_ok(mask: PackedByteArray, nx: int, nz: int, r: int) -> bool:
	# Every maximal run of territory cells, along rows and columns, is at least 2r + 1 long unless the map edge cuts it.
	for axis: int in range(2):
		var lines: int = nz if axis == 0 else nx
		var len: int = nx if axis == 0 else nz
		for a: int in range(lines):
			var run: int = 0
			for b: int in range(len + 1):
				var on: bool = false
				if b < len:
					on = mask[(a * nx + b) if axis == 0 else (b * nx + a)] != 0
				if on:
					run += 1
				elif run > 0:
					var touches_edge: bool = b - run == 0 or b == len
					if run < 2 * r + 1 and not touches_edge:
						return false
					run = 0
	return true


func test_dilation_matches_naive_max_filter_including_edges() -> void:
	var nx: int = 13
	var nz: int = 9
	var src: PackedFloat32Array = PackedFloat32Array()
	for q: int in range(nx * nz):
		src.append(fposmod(q * 7.31, 11.0) - 5.0)
	for r: int in range(0, 5):
		expect_eq(TerritoryDilation.dilate_max(src, nx, nz, r), TerritoryDilation.dilate_max_naive(src, nx, nz, r), "radius %d" % r)
	var mask: PackedByteArray = PackedByteArray()
	mask.resize(nx * nz)
	mask[0] = 1
	mask[4 * nx + 6] = 1
	var d: PackedByteArray = TerritoryDilation.dilate_mask(mask, nx, nz, 2)
	var n: int = 0
	for b: int in d:
		n += b
	expect_eq(n, 3 * 3 + 5 * 5, "a corner cell grows a clipped 3 x 3, an interior cell a 5 x 5")


func test_one_cell_gully_strand_without_radius_and_none_with() -> void:
	var g: TerrainGrid = _two_bowls(1)
	var nx: int = g.nx
	var target: float = _target_for(g, 0.12)
	var plain: TerrainTerritory.Flood = TerrainTerritory.flood_pool(g, _seed_a(nx), 0, target)
	expect_eq(plain.mask[15 * nx + 30], 1, "r = 0 runs down the gully")
	expect_eq(plain.mask[14 * nx + 30], 0, "and it is one cell wide")
	expect_eq(plain.mask[15 * nx + 47], 1, "into the second bowl")
	for frac: float in [0.05, 0.12, 0.2, 0.3]:
		var f: TerrainTerritory.Flood = TerrainTerritory.flood_pool(g, _seed_a(nx), 3, _target_for(g, frac))
		expect(_connected(f.mask, nx, g.nz, _seed_a(nx)), "r = 3 at %.2f is one piece" % frac)
		expect(_row_runs_ok(f.mask, nx, g.nz, 3), "r = 3 at %.2f has no part narrower than 7 cells" % frac)


func test_wide_saddle_fills_and_joins_both_bowls() -> void:
	var g: TerrainGrid = _two_bowls(11)
	var nx: int = g.nx
	for r: int in [0, 3]:
		var f: TerrainTerritory.Flood = TerrainTerritory.flood_pool(g, _seed_a(nx), r, _target_for(g, 0.25))
		expect_eq(f.mask[15 * nx + 12], 1, "bowl A, r = %d" % r)
		expect_eq(f.mask[15 * nx + 47], 1, "bowl B, r = %d" % r)
		expect_eq(f.mask[15 * nx + 30], 1, "the saddle, r = %d" % r)
		expect(_connected(f.mask, nx, g.nz, _seed_a(nx)), "joined, r = %d" % r)


func test_pool_volume_matches_a_direct_sum_and_the_flood_stops_at_the_target() -> void:
	var g: TerrainGrid = _terrain(80, 100)
	var cell_vol: float = CELL * CELL * 400.0
	for r: int in [0, 2]:
		for frac: float in [0.1, 0.35]:
			var target: float = _target_for(g, frac)
			var f: TerrainTerritory.Flood = TerrainTerritory.flood_pool(g, 40 * 80 + 40, r, target)
			var direct: float = 0.0
			for q: int in range(g.data.size()):
				if f.mask[q] != 0:
					direct += maxf(0.0, f.level - g.data[q]) * CELL * CELL
			expect_near(f.volume, direct, 0.001 * direct, "volume is the direct sum (r = %d)" % r)
			if r == 0:
				expect(absf(f.volume - target) <= cell_vol, "stops within a cell's worth: %.0f vs %.0f" % [f.volume, target])
			else:
				expect(f.volume >= target * 0.999, "r = %d reaches the target" % r)
				expect(f.volume <= target * 1.25, "r = %d does not overshoot much: %.0f vs %.0f" % [r, f.volume, target])


func test_radius_zero_reproduces_the_area_flood() -> void:
	var g: TerrainGrid = _terrain(80, 100)
	var seed_q: int = 40 * 80 + 40
	var area: TerrainTerritory.Flood = TerrainTerritory.flood(g, seed_q, 2800)
	var v: float = TerrainTerritory.pool_volume(g, area.mask, area.level)
	var vol: TerrainTerritory.Flood = TerrainTerritory.flood_pool(g, seed_q, 0, v * (1.0 - 1.0e-9))
	expect_eq(vol.mask, area.mask, "the same mask")
	expect_eq(vol.count, 2800)


func test_passage_radius_territory_is_thick_and_deterministic() -> void:
	var g: TerrainGrid = _terrain(80, 100)
	for seed_value: int in range(1, 6):
		var res: TerrainTerritory.Result = TerrainTerritory.run(g, _rules(0.3, 100.0, 30.0), seed_value)
		expect(_row_runs_ok(res.territory, 80, 100, 3), "seed %d: no run narrower than 7 cells" % seed_value)
		expect(res.volume_share >= 0.299, "seed %d: volume share %.3f" % [seed_value, res.volume_share])
		expect_near(res.area_share, float(res.cell_count) / 8000.0, 0.0001)
		var again: TerrainTerritory.Result = TerrainTerritory.run(g, _rules(0.3, 100.0, 30.0), seed_value)
		expect_eq(again.territory, res.territory)
