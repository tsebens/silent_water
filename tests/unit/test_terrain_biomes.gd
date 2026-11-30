extends TestCase
## BiomeMap: biome weights on constructed grids, plus the shipped biome Resources. No scene tree.

const CELL: float = 10.0
const N: int = 41


func _grid(f: Callable) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(N, N, CELL)
	for j: int in range(N):
		for i: int in range(N):
			g.set_cell(i, j, f.call(i, j))
	return g


func _run(h: TerrainGrid, sed: float = 0.0, seed_value: int = 5) -> BiomeMap.Result:
	var s: TerrainGrid = TerrainGrid.create(N, N, CELL, sed)
	var classes: LandformClasses.Result = LandformClasses.run(h, LandformClassRules.new())
	return BiomeMap.run(h, s, null, classes.classes, BiomeMap.load_defs(), seed_value)


func _def(id: StringName) -> BiomeDef:
	for d: BiomeDef in BiomeMap.load_defs():
		if d.id == id:
			return d
	return null


func test_the_five_biomes_are_found_by_scanning() -> void:
	var ids: Array[StringName] = []
	for d: BiomeDef in BiomeMap.load_defs():
		ids.append(d.id)
	for id: StringName in [&"mud_flat", &"reef", &"sediment_plain", &"vent_field", &"hard_ground"]:
		expect(ids.has(id), "found %s" % id)


func test_weights_sum_to_one_and_every_cell_has_a_biome() -> void:
	var r: BiomeMap.Result = _run(_grid(func(i: int, j: int) -> float: return -150.0 - 4.0 * i + 30.0 * sin(j * 0.5)), 1.0)
	for j: int in range(N):
		for i: int in range(N):
			var sum: float = 0.0
			for s: int in range(r.ids.size()):
				sum += r.weight_at(i, j, s)
			if absf(sum - 1.0) > 0.001 or r.count_at(i, j) < 1:
				expect(false, "cell %d,%d sums to %f" % [i, j, sum])
				return
	expect(true, "all cells sum to one")


func test_no_reef_outside_its_depth_range_or_at_a_chasm_floor() -> void:
	var reef: BiomeDef = _def(&"reef")
	# Shelf at 100 m falling to a chasm floor at 600 m.
	var h: TerrainGrid = _grid(func(i: int, _j: int) -> float: return -100.0 - 25.0 * maxf(0.0, i - 15.0) if i < 35 else -600.0)
	var r: BiomeMap.Result = _run(h)
	var any_reef: bool = false
	for j: int in range(N):
		for i: int in range(N):
			var w: float = r.weight_of(i, j, &"reef")
			any_reef = any_reef or w > 0.0
			if w > 0.0 and (-h.get_cell(i, j) < reef.depth_min or -h.get_cell(i, j) > reef.depth_max):
				expect(false, "reef at depth %f" % -h.get_cell(i, j))
				return
	expect(any_reef, "the shelf has some reef")
	expect_near(r.weight_of(39, 20, &"reef"), 0.0, 0.0001, "none at the chasm floor")


func test_hard_ground_only_on_rock_slopes_ridges_and_flanks() -> void:
	var h: TerrainGrid = _grid(func(i: int, j: int) -> float:
		return -300.0 + 40.0 * sin(i * 0.4) + 6.0 * j)
	var r: BiomeMap.Result = _run(h)
	var hard: BiomeDef = _def(&"hard_ground")
	var classes: PackedByteArray = LandformClasses.run(h, LandformClassRules.new()).classes
	var found: bool = false
	for j: int in range(N):
		for i: int in range(N):
			if r.weight_of(i, j, &"hard_ground") <= 0.0:
				continue
			found = true
			var name: StringName = LandformClasses.NAMES[classes[j * N + i]]
			if not hard.landforms.has(name) or BiomeMap.slope_deg(h, i, j) < hard.slope_min:
				expect(false, "hard ground on %s at %d,%d" % [name, i, j])
				return
	expect(found, "some hard ground on a steep rolling field")
	# A thick sediment blanket is not rock.
	var soft: BiomeMap.Result = _run(h, 5.0)
	for j: int in range(N):
		for i: int in range(N):
			if soft.weight_of(i, j, &"hard_ground") > 0.0:
				expect(false, "hard ground under 5 m of sediment")
				return


func test_edge_cells_blend_two_biomes() -> void:
	# Level seabed whose depth crosses the reef's upper limit across the grid: reef and the plain interleave there.
	var reef: BiomeDef = _def(&"reef")
	var h: TerrainGrid = _grid(func(i: int, _j: int) -> float: return -(reef.depth_max - 40.0 + 2.0 * i))
	var r: BiomeMap.Result = _run(h)
	var blended: int = 0
	for j: int in range(N):
		for i: int in range(N):
			if r.weight_of(i, j, &"reef") > 0.0 and r.count_at(i, j) >= 2:
				blended += 1
	expect(blended > 0, "cells near the reef limit hold reef and another biome")


func test_vents_pull_in_the_vent_field() -> void:
	var h: TerrainGrid = _grid(func(_i: int, _j: int) -> float: return -400.0)
	var vent: TerrainGrid = _grid(func(i: int, j: int) -> float: return CELL * Vector2(i - 20, j - 20).length())
	var classes: PackedByteArray = LandformClasses.run(h, LandformClassRules.new()).classes
	var r: BiomeMap.Result = BiomeMap.run(h, TerrainGrid.create(N, N, CELL, 0.0), vent, classes, BiomeMap.load_defs(), 5)
	expect_eq(r.dominant(20, 20), &"vent_field", "the vent cell")
	expect_near(r.weight_of(0, 0, &"vent_field"), 0.0, 0.0001, "none far from it")


func test_the_same_seed_gives_the_same_weights() -> void:
	var h: TerrainGrid = _grid(func(i: int, j: int) -> float: return -180.0 - 3.0 * i + 10.0 * sin(j * 0.6))
	expect_eq(_run(h, 1.0, 9).weights, _run(h, 1.0, 9).weights, "deterministic")


func test_the_generator_stores_the_biome_map() -> void:
	var stations: StationList = load("res://src/terrain/placeholder_stations.tres") as StationList
	var out: TerrainOutput = TerrainGenerator.generate(MapPreset.new(), stations, TerrainRules.new(), 11, null, false)
	if out.stopped_at == &"early_gate":
		return
	expect(out.timings_ms.has(&"biomes"), "the stage is timed")
	expect(out.biome_map != null, "stored on the output")
	if out.biome_map != null:
		expect_eq(out.biome_map.weights.size(), out.height.size() * out.biome_map.ids.size(), "weights per cell")
