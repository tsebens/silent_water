extends TestCase
## Generated stations, saved terrain slices (M32.10, #2346): a slice samples exactly as the terrain it was cut from,
## refuses to save when too small, and every slice saved under tests/fixtures/station_sites sites the station at the
## rung pinned when it was saved, with no terrain generated. After a deliberate siting change, re-pin with
## `godot --headless --path . --script tools/station_runs.gd -- --repin-slices` and say so in the PR.

const LIBRARY: StructureLibrary = preload("res://assets/station_gen/library.tres")
const RESEARCH: StationRecipeRules = preload("res://assets/station_gen/rules/research.tres")
const SITING: SitingRules = preload("res://assets/station_gen/siting.tres")

const CELLS: int = 40
const CELL_M: float = 10.0


func _setup() -> StationTrial.Setup:
	var s: StationTrial.Setup = StationTrial.Setup.new()
	s.brief = StationBrief.new()
	s.brief.id = &"station_lab"
	s.brief.station_class = &"research"
	s.brief.crew = 10
	s.rules = RESEARCH
	s.library = LIBRARY
	s.siting = SITING
	return s


## A rumpled shelf falling into a chasm beyond z = 140, with the station placed at (60, 100): off the map's centre,
## so the window does not start at cell zero.
func _terrain(id: StringName) -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.ok = true
	out.height = TerrainGrid.create(CELLS, CELLS, CELL_M)
	var chasm: TerrainGrid = TerrainGrid.create(CELLS, CELLS, CELL_M, INF)
	for j: int in range(CELLS):
		for i: int in range(CELLS):
			var p: Vector2 = out.height.cell_to_world(i, j)
			var y: float = -200.0 + p.x * 0.02 + sin(p.x * 0.07) * 1.3 + cos(p.y * 0.05) * 0.9
			out.height.set_cell(i, j, -260.0 if p.y > 140.0 else y)
			chasm.set_cell(i, j, maxf(0.0, 140.0 - p.y))
	out.features[&"chasm"] = chasm
	var placed: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
	placed.id = id
	placed.x = 60.0
	placed.z = 100.0
	placed.y = -199.0
	out.placements[id] = placed
	return out


func _trial(setup: StationTrial.Setup, seed_value: int = 7) -> StationTrial:
	var cache: Dictionary = {setup.terrain_key(setup.recipe(), seed_value): _terrain(setup.brief.id)}
	return StationTrial.run(setup, seed_value, cache)


func test_slice_samples_like_the_full_grid() -> void:
	var setup: StationTrial.Setup = _setup()
	var t: StationTrial = _trial(setup)
	expect_eq(t.outcome, StationTrial.Outcome.SITED, "sited: %s" % t.summary())
	var s: TerrainSlice = TerrainSlice.cut(t, setup)
	expect(s.window.size.x < CELLS and s.window.position.x > 0, "a window, not the whole map: %s" % s.window)
	var sliced: TerrainOutput = s.terrain()
	var full: TerrainGrid = t.terrain.height
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	var reach: float = t.recipe.footprint_m + TerrainSlice.MARGIN_M - CELL_M
	for k: int in range(200):
		var x: float = s.site.x + rng.randf_range(-reach, reach)
		var z: float = s.site.y + rng.randf_range(-reach, reach)
		expect_eq(sliced.height.sample(x, z), full.sample(x, z), "height at (%.2f, %.2f)" % [x, z])
		expect_eq(sliced.features[&"chasm"].sample(x, z), t.terrain.features[&"chasm"].sample(x, z), "chasm field")
	expect_eq((sliced.height as TerrainSlice.Grid).misses, 0, "no reads outside the window")
	sliced.height.sample(s.site.x + 5000.0, s.site.y)
	expect((sliced.height as TerrainSlice.Grid).misses > 0, "a read outside the window counts")


func test_siting_on_a_slice_matches_the_full_terrain() -> void:
	var setup: StationTrial.Setup = _setup()
	var t: StationTrial = _trial(setup)
	var s: TerrainSlice = TerrainSlice.cut(t, setup)
	expect_eq(s.problems(t, setup), PackedStringArray(), "the slice can be saved")
	var again: TerrainSlice.Siting = s.site_station(LIBRARY, SITING)
	expect_eq(again.result.program.to_bytes(), t.result.program.to_bytes(), "byte-identical programs")
	expect_eq(s.rung, t.rung(), "the rung is pinned")


func test_a_slice_too_small_is_refused() -> void:
	var setup: StationTrial.Setup = _setup()
	var t: StationTrial = _trial(setup)
	var tiny: TerrainSlice = TerrainSlice.cut(t, setup, -t.recipe.footprint_m + CELL_M)
	var bad: PackedStringArray = tiny.problems(t, setup)
	expect(not bad.is_empty(), "a window smaller than the site is refused")
	expect(" ".join(bad).contains("outside the window"), "for reading outside it: %s" % bad)


func test_slice_round_trips_through_a_file() -> void:
	var setup: StationTrial.Setup = _setup()
	var t: StationTrial = _trial(setup)
	var dir: String = "user://test_station_slices"
	var path: String = TerrainSlice.save(t, setup, dir)
	expect(not path.begins_with("error"), path)
	var back: TerrainSlice = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as TerrainSlice
	expect(back != null, "loads")
	if back == null:
		return
	expect_eq(back.seed_value, 7, "seed")
	expect_eq(back.generator_version, TerrainCache.GENERATOR_VERSION, "generator version")
	expect_eq(back.site_station(LIBRARY, SITING).result.program.to_bytes(), t.result.program.to_bytes(),
		"the saved slice sites the same program")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_saved_slices_reach_their_pinned_rung() -> void:
	var slices: Array[TerrainSlice] = TerrainSlice.load_all()
	expect(slices.size() >= 4, "the saved slices load: %d" % slices.size())
	for s: TerrainSlice in slices:
		var name: String = s.resource_path.get_file()
		var again: TerrainSlice.Siting = s.site_station(LIBRARY, SITING)
		expect_eq(again.misses, 0, "%s: siting stays inside the slice" % name)
		expect_eq(again.result.rung, s.rung, "%s: the pinned rung (saved as \"%s\"); re-pin with tools/station_runs.gd -- --repin-slices after a deliberate siting change" % [name, s.summary])
		expect(not again.result.program.structures.is_empty(), "%s: structures placed" % name)
		expect_eq(again.result.program.problems(LIBRARY), PackedStringArray(), "%s: program problems" % name)


func test_lab_saves_a_slice_per_sited_seed() -> void:
	var m: StationLabModel = StationLabModel.new()
	m.first_seed = 30
	m.seed_count = 2
	var setup: StationTrial.Setup = m.setup()
	for sd: int in [30, 31]:
		m.cache[setup.terrain_key(setup.recipe(), sd)] = _terrain(setup.brief.id)
	m.run()
	var dir: String = "user://test_station_lab_slices"
	var lines: PackedStringArray = m.save_slices(dir)
	expect_eq(lines.size(), 2, "a line per sited seed: %s" % lines)
	for l: String in lines:
		expect(not l.begins_with("error"), l)
		expect(FileAccess.file_exists(l), "%s written" % l)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(l))
	m.free()
