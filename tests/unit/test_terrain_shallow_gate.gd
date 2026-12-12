extends TestCase
## ShallowGate: the shallow share and the compactness of the shallow ground, on synthetic grids.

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


func test_share_under_the_minimum_is_rejected() -> void:
	var g: TerrainGrid = _deep()
	_rect(g, 10, 25, 10, 25)
	var rules: ShallowRules = ShallowRules.new()
	var share: float = ShallowGate.share_within(g, rules.band_m)
	expect(share > 0.0, "some shallow ground")
	rules.min_share = share * 0.5
	expect(ShallowGate.check(g, rules).ok, "over the minimum passes")
	rules.min_share = share * 2.0
	var r: ShallowGate.Result = ShallowGate.check(g, rules)
	expect(not r.ok, "under the minimum is rejected")
	expect(r.reasons[0].contains("shallow share"), "the reason names the share, got %s" % r.reasons)
	expect_near(r.share, share, 0.000001, "the result carries the share")
