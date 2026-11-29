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


func _rules(area: float = 0.35, margin: float = 100.0) -> TerrainRules:
	var r: TerrainRules = TerrainRules.new()
	r.layout.area_frac = area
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
		expect_eq(res.cell_count, int(0.35 * 80 * 100), "covers the configured share")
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
