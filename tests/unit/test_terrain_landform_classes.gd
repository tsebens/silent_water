extends TestCase
## LandformClasses: the ten-class map on constructed heightfields. No scene tree.

const CELL: float = 10.0
const N: int = 41


func _grid(f: Callable) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(N, N, CELL)
	for j: int in range(N):
		for i: int in range(N):
			g.set_cell(i, j, f.call(i, j))
	return g


func _run(g: TerrainGrid) -> LandformClasses.Result:
	return LandformClasses.run(g, LandformClassRules.new())


func _radius(i: int, j: int) -> float:
	return Vector2(i - 20, j - 20).length()


func test_a_plane_is_flat() -> void:
	var r: LandformClasses.Result = _run(_grid(func(_i: int, _j: int) -> float: return -100.0))
	for c: int in r.classes:
		if c != LandformClasses.FLAT:
			expect(false, "a level plane is all flat, got class %d" % c)
			return
	expect_eq(r.classes.size(), N * N, "one byte per cell")


func test_a_cone_has_a_peak_with_slope_cells_around_it() -> void:
	var r: LandformClasses.Result = _run(_grid(func(i: int, j: int) -> float: return -100.0 - 5.0 * _radius(i, j)))
	expect_eq(r.class_at(20, 20), LandformClasses.PEAK, "the apex is a peak")
	var slopes: int = 0
	for j: int in range(N):
		for i: int in range(N):
			var d: float = _radius(i, j)
			if d >= 8.0 and d <= 12.0 and r.class_at(i, j) == LandformClasses.SLOPE:
				slopes += 1
	expect(slopes >= 10, "the flank ring is mostly slope, got %d" % slopes)


func test_a_trough_has_a_valley_along_its_floor() -> void:
	var r: LandformClasses.Result = _run(_grid(func(i: int, _j: int) -> float: return -100.0 + 5.0 * absf(i - 20.0)))
	expect_eq(r.class_at(20, 20), LandformClasses.VALLEY, "the floor is valley")


func test_a_ridge_line_is_a_ridge() -> void:
	var r: LandformClasses.Result = _run(_grid(func(i: int, _j: int) -> float: return -100.0 - 5.0 * absf(i - 20.0)))
	expect_eq(r.class_at(20, 20), LandformClasses.RIDGE, "the crest is ridge")


func test_a_bowl_has_a_pit_at_its_centre() -> void:
	var r: LandformClasses.Result = _run(_grid(func(i: int, j: int) -> float: return -100.0 + 5.0 * _radius(i, j)))
	expect_eq(r.class_at(20, 20), LandformClasses.PIT, "the bottom is a pit")


func test_the_rules_set_the_scale_and_the_flatness() -> void:
	var tilt: TerrainGrid = _grid(func(i: int, _j: int) -> float: return -100.0 + 0.5 * i)
	var rules: LandformClassRules = LandformClassRules.new()
	expect_eq(LandformClasses.run(tilt, rules).class_at(20, 20), LandformClasses.FLAT, "a 3 degree tilt is under 3.0 deg")
	rules.flat_deg = 0.5
	expect_eq(LandformClasses.run(tilt, rules).class_at(20, 20), LandformClasses.SLOPE, "and a slope under a finer threshold")


func test_the_same_grid_gives_the_same_classes() -> void:
	var g: TerrainGrid = _grid(func(i: int, j: int) -> float: return -100.0 - 5.0 * _radius(i, j) + 3.0 * sin(i * 0.7) * cos(j * 0.4))
	expect_eq(_run(g).classes, _run(g).classes, "deterministic")


func test_the_generator_stores_the_classes_and_times_the_stage() -> void:
	var stations: StationList = load("res://src/terrain/placeholder_stations.tres") as StationList
	var out: TerrainOutput = TerrainGenerator.generate(MapPreset.new(), stations, TerrainRules.new(), 11, null, false)
	expect(out.timings_ms.has(&"landform_classes"), "the stage is timed")
	if out.height != null and out.stopped_at != &"early_gate":
		expect_eq(out.landform_classes.size(), out.height.size(), "a class per cell")
	var logged: bool = false
	for line: String in out.log:
		logged = logged or line.begins_with("landform classes:")
	expect(logged, "the stage is logged")
