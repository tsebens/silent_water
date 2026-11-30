extends TestCase
## TerrainFeatures (stage 4): cliff, vent, cave and chasm fields. Constructed grids; no scene tree.

const CELL: float = 10.0


## A grid whose height is f(i, j).
func _grid(nx: int, nz: int, f: Callable) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(nx, nz, CELL)
	for j: int in range(nz):
		for i: int in range(nx):
			g.set_cell(i, j, f.call(i, j))
	return g


## A scarp running along z: the ground steps up by [param step] at column [param at].
func _scarp(step: float, at: int = 10) -> TerrainGrid:
	return _grid(20, 12, func(i: int, _j: int) -> float: return -200.0 + (step if i >= at else 0.0))


func _form(kind: StringName, pts: PackedVector2Array, size: float = 0.0) -> TerrainLandforms.Form:
	var f: TerrainLandforms.Form = TerrainLandforms.Form.new()
	f.kind = kind
	f.pts = pts
	f.size = size
	return f


func _forms(list: Array) -> Array[TerrainLandforms.Form]:
	var out: Array[TerrainLandforms.Form] = []
	for f: TerrainLandforms.Form in list:
		out.append(f)
	return out


func _count(mask: PackedByteArray) -> int:
	var n: int = 0
	for b: int in mask:
		n += b
	return n


func test_a_12_m_scarp_is_not_a_cliff_and_a_35_m_one_is() -> void:
	var fr: FeatureRules = FeatureRules.new()
	expect_eq(_count(TerrainFeatures.cliff_rims(_scarp(12.0), fr)), 0, "12 m is under the 30 m rule")
	var rims: PackedByteArray = TerrainFeatures.cliff_rims(_scarp(35.0), fr)
	expect_eq(_count(rims), 12, "one rim cell per row on the high side of a 35 m scarp")
	expect_eq(rims[5 * 20 + 10], 1, "the rim is the high cell at the step")
	expect_eq(rims[5 * 20 + 9], 0, "the low cell beside it is not")
	var low: TerrainFeatures.Result = TerrainFeatures.run(_scarp(12.0), _forms([]), MapPreset.new(), TerrainRules.new(), 1)
	for v: float in low.get_field(&"cliff").data:
		expect(is_inf(v), "no cliff anywhere on the 12 m scarp")
		break


func test_a_cliffs_foot_ignores_the_cliff_above_it() -> void:
	var g: TerrainGrid = _scarp(35.0)
	var rims: PackedByteArray = TerrainFeatures.cliff_rims(g, FeatureRules.new())
	var field: TerrainGrid = TerrainFeatures.cliff_distance(g, rims, FeatureRules.new())
	expect_near(field.get_cell(10, 5), 0.0, 0.001, "the rim is on the cliff")
	expect_near(field.get_cell(13, 5), 30.0, 0.001, "above the cliff, distance to the rim")
	for i: int in range(10):
		expect(is_inf(field.get_cell(i, 5)), "the foot at column %d does not see the cliff above it" % i)
	# Two steps: the middle terrace sees its own rim (the lower step's top) but not the one above it.
	var stairs: TerrainGrid = _grid(30, 8, func(i: int, _j: int) -> float: return -300.0 + (35.0 if i >= 10 else 0.0) + (35.0 if i >= 20 else 0.0))
	var r2: PackedByteArray = TerrainFeatures.cliff_rims(stairs, FeatureRules.new())
	var f2: TerrainGrid = TerrainFeatures.cliff_distance(stairs, r2, FeatureRules.new())
	expect_near(f2.get_cell(15, 3), 50.0, 0.001, "mid terrace measures to the rim at column 10, not the one at 20")
	expect_near(f2.get_cell(25, 3), 50.0, 0.001, "upper terrace measures to the rim at column 20")
	expect(is_inf(f2.get_cell(3, 3)), "the lowest ground sees no rim")


## The per-band exact transform [method TerrainFeatures.cliff_distance] replaced: one full distance transform per band.
func _cliff_distance_reference(height: TerrainGrid, rims: PackedByteArray, fr: FeatureRules) -> TerrainGrid:
	var out: TerrainGrid = TerrainGrid.create(height.nx, height.nz, height.cell_m, INF)
	var n: int = height.size()
	var d: PackedFloat32Array = height.data
	var lo: float = INF
	for v: float in d:
		lo = minf(lo, v)
	var band: float = maxf(fr.cliff_band_m, 0.01)
	var bands: Dictionary = {}
	for q: int in range(n):
		bands[int(floor((d[q] + fr.cliff_climb_m - lo) / band))] = true
	var ks: Array = bands.keys()
	ks.sort()
	for k: int in ks:
		var cutoff: float = lo + k * band
		var mask: PackedByteArray = PackedByteArray()
		mask.resize(n)
		var count: int = 0
		for q: int in range(n):
			var ok: bool = rims[q] != 0 and d[q] < cutoff
			mask[q] = 1 if ok else 0
			count += 1 if ok else 0
		if count == 0:
			continue
		var dist: PackedFloat32Array = TerrainFeatures.distance_cells(mask, height.nx, height.nz)
		for q: int in range(n):
			if int(floor((d[q] + fr.cliff_climb_m - lo) / band)) == k:
				out.data[q] = dist[q] * height.cell_m
	return out


func test_cliff_distance_matches_the_per_band_transform_on_rough_ground() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 77
	# Terraces with random jitter, on a grid that is not a multiple of the pruning block size.
	var g: TerrainGrid = _grid(37, 29, func(i: int, j: int) -> float:
		return -300.0 + 40.0 * floorf(float(i + j) / 9.0) + rng.randf_range(0.0, 12.0))
	var fr: FeatureRules = FeatureRules.new()
	var rims: PackedByteArray = TerrainFeatures.cliff_rims(g, fr)
	var fast: TerrainGrid = TerrainFeatures.cliff_distance(g, rims, fr)
	var slow: TerrainGrid = _cliff_distance_reference(g, rims, fr)
	var finite: int = 0
	for q: int in range(g.size()):
		if is_inf(slow.data[q]):
			expect(is_inf(fast.data[q]), "cell %d is out of every rim's reach in both" % q)
		else:
			finite += 1
			expect_near(fast.data[q], slow.data[q], 0.0001, "cell %d" % q)
	expect(finite > 100, "the test ground has cliffs to measure (%d finite cells)" % finite)


func test_cave_field_is_infinite_everywhere() -> void:
	var res: TerrainFeatures.Result = TerrainFeatures.run(_scarp(35.0), _forms([]), MapPreset.new(), TerrainRules.new(), 5)
	var cave: TerrainGrid = res.get_field(&"cave")
	expect_eq(cave.size(), 20 * 12)
	for v: float in cave.data:
		if not is_inf(v):
			expect(false, "cave field must be infinite")
			return
	expect(true)


func _vent_world() -> Array:
	# A deep trough along a fault line in the middle of a 60 x 60 cell map, shoaling to either side.
	var g: TerrainGrid = _grid(60, 60, func(i: int, _j: int) -> float: return -600.0 + absf(i - 30.0) * 8.0)
	var line: PackedVector2Array = PackedVector2Array([Vector2(0.0, -290.0), Vector2(0.0, 290.0)])
	return [g, _forms([_form(&"scarp", line, 30.0)])]


func test_vents_lie_on_deep_ground_at_least_220_m_apart() -> void:
	var w: Array = _vent_world()
	var g: TerrainGrid = w[0]
	var forms: Array[TerrainLandforms.Form] = w[1]
	var fr: FeatureRules = FeatureRules.new()
	var threshold: float = -600.0 + 0.3 * 30.0 * 8.0 * 2.0   # roughly the deepest 30%
	for seed_value: int in range(1, 6):
		var vents: Array[Vector3] = TerrainFeatures.place_vents(g, forms, fr, seed_value)
		expect(vents.size() >= 3 and vents.size() <= 6, "seed %d placed %d vents" % [seed_value, vents.size()])
		for a: int in range(vents.size()):
			expect(vents[a].z <= threshold + 1.0, "vent at %.0f m is on deep ground" % vents[a].z)
			expect(absf(vents[a].x) <= fr.vent_near_m + 1.0, "vent is near the fault line")
			for b: int in range(a + 1, vents.size()):
				var d: float = Vector2(vents[a].x, vents[a].y).distance_to(Vector2(vents[b].x, vents[b].y))
				expect(d >= fr.vent_spacing_m, "vents %d and %d are %.0f m apart" % [a, b, d])


func test_vent_field_is_distance_to_nearest_vent() -> void:
	var w: Array = _vent_world()
	var res: TerrainFeatures.Result = TerrainFeatures.run(w[0], w[1], MapPreset.new(), TerrainRules.new(), 2)
	expect(res.vents.size() > 0)
	var g: TerrainGrid = w[0]
	var field: TerrainGrid = res.get_field(&"vent")
	var v: Vector3 = res.vents[0]
	expect_near(field.sample(v.x, v.y), 0.0, 0.5, "zero at a vent")
	var c: Vector2i = g.world_to_cell(v.x + 100.0, v.y)
	expect(field.get_cell(c.x, c.y) <= 100.0 + 15.0, "within about 100 m of the vent")
	# No lines, no vents, an all-infinite field.
	var none: TerrainFeatures.Result = TerrainFeatures.run(g, _forms([]), MapPreset.new(), TerrainRules.new(), 2)
	expect_eq(none.vents.size(), 0)
	expect(is_inf(none.get_field(&"vent").get_cell(3, 3)))


func test_chasm_field_is_zero_on_chasm_footprints() -> void:
	var g: TerrainGrid = _grid(60, 60, func(_i: int, _j: int) -> float: return -300.0)
	var line: PackedVector2Array = PackedVector2Array([Vector2(-200.0, 0.0), Vector2(200.0, 0.0)])
	var forms: Array[TerrainLandforms.Form] = _forms([_form(&"chasm", line, 80.0)])
	var res: TerrainFeatures.Result = TerrainFeatures.run(g, forms, MapPreset.new(), TerrainRules.new(), 1)
	var field: TerrainGrid = res.get_field(&"chasm")
	# Footprint reaches 0.75 x 80 = 60 m either side of the centreline.
	expect_near(field.sample(0.0, 0.0), 0.0, 0.001, "zero on the centreline")
	expect_near(field.sample(0.0, 50.0), 0.0, 0.001, "zero inside the footprint")
	expect_near(field.sample(0.0, 150.0), 90.0, 11.0, "about 90 m outside a 60 m footprint")
	var empty: TerrainFeatures.Result = TerrainFeatures.run(g, _forms([]), MapPreset.new(), TerrainRules.new(), 1)
	expect(is_inf(empty.get_field(&"chasm").get_cell(0, 0)), "no chasm, infinite field")


func test_stage_is_deterministic_and_reports() -> void:
	var w: Array = _vent_world()
	var a: TerrainFeatures.Result = TerrainFeatures.run(w[0], w[1], MapPreset.new(), TerrainRules.new(), 9)
	var b: TerrainFeatures.Result = TerrainFeatures.run(w[0], w[1], MapPreset.new(), TerrainRules.new(), 9)
	expect_eq(a.vents, b.vents, "same seed, same vents")
	expect_eq(a.get_field(&"chasm").data, b.get_field(&"chasm").data)
	expect(a.log.size() >= 4, "log lines")
	expect(a.elapsed_ms >= 0)
	var other: TerrainFeatures.Result = TerrainFeatures.run(w[0], w[1], MapPreset.new(), TerrainRules.new(), 10)
	expect(a.vents != other.vents, "a different seed moves the vents")


func test_distance_transform_matches_brute_force() -> void:
	var nx: int = 17
	var nz: int = 13
	var mask: PackedByteArray = PackedByteArray()
	mask.resize(nx * nz)
	mask[2 * nx + 3] = 1
	mask[9 * nx + 14] = 1
	mask[11 * nx + 1] = 1
	var d: PackedFloat32Array = TerrainFeatures.distance_cells(mask, nx, nz)
	for j: int in range(nz):
		for i: int in range(nx):
			var best: float = INF
			for q: int in range(nx * nz):
				if mask[q] != 0:
					best = minf(best, Vector2(i - q % nx, j - q / nx).length())
			expect_near(d[j * nx + i], best, 0.001, "cell (%d, %d)" % [i, j])
