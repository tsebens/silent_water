extends TestCase
## ShallowGate: bank compactness and the remap's slope-factor bounds, on synthetic grids.

const N: int = 40


## A grid at -200 m with the cells in [param i0, i1) x [param j0, j1) lifted to -10 m.
func _rect(g: TerrainGrid, i0: int, i1: int, j0: int, j1: int) -> void:
	for j: int in range(j0, j1):
		for i: int in range(i0, i1):
			g.set_cell(i, j, -10.0)


func _deep() -> TerrainGrid:
	return TerrainGrid.create(N, N, 10.0, -200.0)


func test_a_single_compact_bank_passes() -> void:
	var g: TerrainGrid = _deep()
	_rect(g, 10, 25, 10, 25)
	var r: ShallowGate.Result = ShallowGate.check(g, ShallowRules.new())
	expect(r.ok, "compact bank passes: %s" % ", ".join(r.reasons))
	expect_eq(r.patches, 1)
	expect_eq(r.largest_cells, 225)
	expect(absf(r.thickness_m - 225.0 * 10.0 / 60.0) < 0.001, "thickness is area over perimeter, got %f" % r.thickness_m)


func test_a_sliver_is_rejected_as_too_thin() -> void:
	var g: TerrainGrid = _deep()
	_rect(g, 2, 38, 20, 21)
	var r: ShallowGate.Result = ShallowGate.check(g, ShallowRules.new())
	expect(not r.ok, "a one-cell-wide strip is too thin")
	expect(r.patch_share >= 0.99, "it is the only patch")
	expect(r.thickness_m < 25.0, "thin, got %f" % r.thickness_m)


func test_a_scattered_map_fails_the_largest_patch_share() -> void:
	var g: TerrainGrid = _deep()
	# Four separate 5x5 blocks: the largest holds a quarter of the shallow area.
	_rect(g, 2, 7, 2, 7)
	_rect(g, 20, 25, 2, 7)
	_rect(g, 2, 7, 20, 25)
	_rect(g, 20, 25, 20, 25)
	var rules: ShallowRules = ShallowRules.new()
	rules.min_patch_thickness_m = 0.0
	var r: ShallowGate.Result = ShallowGate.check(g, rules)
	expect(not r.ok, "scattered patches are rejected")
	expect_eq(r.patches, 4)
	expect(absf(r.patch_share - 0.25) < 0.001, "share is a quarter, got %f" % r.patch_share)


func test_patches_connect_by_edges_not_corners() -> void:
	var g: TerrainGrid = _deep()
	g.set_cell(5, 5, -10.0)
	g.set_cell(6, 6, -10.0)
	var r: ShallowGate.Result = ShallowGate.check(g, ShallowRules.new())
	expect_eq(r.patches, 2)


func _remap(lo: float, hi: float) -> ShallowRemap.Result:
	var m: ShallowRemap.Result = ShallowRemap.Result.new()
	m.min_slope_factor = lo
	m.max_slope_factor = hi
	return m


func test_slope_bounds_reject_outside_and_pass_inside() -> void:
	var g: TerrainGrid = _deep()
	_rect(g, 10, 25, 10, 25)
	var rules: ShallowRules = ShallowRules.new()
	expect(ShallowGate.check(g, rules, _remap(0.5, 1.9)).ok, "inside passes")
	expect(not ShallowGate.check(g, rules, _remap(0.5, 2.1)).ok, "over 2.0 rejected")
	expect(not ShallowGate.check(g, rules, _remap(0.2, 1.2)).ok, "under 0.3 rejected")
	expect(ShallowGate.check(g, rules, _remap(1.0, 1.0)).ok, "an unapplied remap passes")


func test_the_gate_is_deterministic() -> void:
	var g: TerrainGrid = _deep()
	_rect(g, 3, 9, 3, 9)
	_rect(g, 20, 33, 12, 30)
	var a: ShallowGate.Result = ShallowGate.check(g, ShallowRules.new())
	var b: ShallowGate.Result = ShallowGate.check(g, ShallowRules.new())
	expect_eq(a.ok, b.ok)
	expect_eq(a.largest_cells, b.largest_cells)
	expect_eq(a.thickness_m, b.thickness_m)
	expect(a.largest_mask == b.largest_mask, "same largest patch")
	expect_eq(a.log, b.log)
