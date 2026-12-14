extends TestCase
## Generated stations, step 3 (M32.3): the Station Lab's trial runner, its counts, its drawing and its model, on a
## synthetic shelf put straight into the terrain cache (no terrain is generated here).

const LIBRARY: StructureLibrary = preload("res://assets/station_gen/library.tres")
const RESEARCH: StationRecipeRules = preload("res://assets/station_gen/rules/research.tres")
const SITING: SitingRules = preload("res://assets/station_gen/siting.tres")
const RUNS: GDScript = preload("res://tools/station_runs.gd")

const CELLS: int = 30
const CELL_M: float = 10.0


func _setup(crew: int = 10) -> StationTrial.Setup:
	var s: StationTrial.Setup = StationTrial.Setup.new()
	s.brief = StationBrief.new()
	s.brief.id = &"station_lab"
	s.brief.station_class = &"research"
	s.brief.crew = crew
	s.rules = RESEARCH
	s.library = LIBRARY
	s.siting = SITING
	return s


## A shelf at -200 m falling into a chasm beyond z = 40, with the station placed at the origin.
func _shelf(id: StringName) -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.ok = true
	out.height = TerrainGrid.create(CELLS, CELLS, CELL_M)
	var chasm: TerrainGrid = TerrainGrid.create(CELLS, CELLS, CELL_M)
	for j: int in range(CELLS):
		for i: int in range(CELLS):
			var p: Vector2 = out.height.cell_to_world(i, j)
			out.height.set_cell(i, j, -260.0 if p.y > 40.0 else -200.0 + p.x * 0.02)
			chasm.set_cell(i, j, maxf(0.0, 40.0 - p.y))
	out.features[&"chasm"] = chasm
	var placed: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
	placed.id = id
	placed.y = -200.0
	out.placements[id] = placed
	return out


## A cache holding the shelf for [param seed_value] under [param setup]'s key.
func _cache(setup: StationTrial.Setup, seed_value: int) -> Dictionary:
	return {setup.terrain_key(setup.recipe(), seed_value): _shelf(setup.brief.id)}


func test_station_takes_a_placeholders_place() -> void:
	var setup: StationTrial.Setup = _setup()
	var base: StationList = DiveTerrain.stations()
	var list: StationList = setup.stations(setup.recipe())
	expect_eq(list.stations.size(), base.stations.size(), "same number of sites")
	var ids: Array[StringName] = []
	for e: StationEntry in list.stations:
		ids.append(e.id)
	expect(ids.has(&"station_lab"), "the station's entry is in")
	expect(not ids.has(setup.replace_id), "in place of %s" % setup.replace_id)
	setup.brief.id = &"station_a"
	var own: StationList = setup.stations(setup.recipe())
	expect_eq(own.stations.size(), base.stations.size(), "an entry with a placeholder's id replaces that one")
	expect(own.stations.any(func(e: StationEntry) -> bool: return e.id == setup.replace_id), "and keeps %s" % setup.replace_id)


func test_terrain_key_follows_the_site_entry_only() -> void:
	var a: StationTrial.Setup = _setup()
	var b: StationTrial.Setup = _setup()
	b.siting = SITING.duplicate() as SitingRules
	b.siting.gap_m = 9.0
	expect_eq(a.terrain_key(a.recipe(), 5), b.terrain_key(b.recipe(), 5), "siting does not reach the terrain")
	expect(a.terrain_key(a.recipe(), 5) != a.terrain_key(a.recipe(), 6), "the seed does")
	var big: StationTrial.Setup = _setup(40)
	expect(a.terrain_key(a.recipe(), 5) != big.terrain_key(big.recipe(), 5), "a bigger crew widens the site")


func test_trial_sites_on_cached_terrain_and_resites() -> void:
	var setup: StationTrial.Setup = _setup()
	var cache: Dictionary = _cache(setup, 7)
	var t: StationTrial = StationTrial.run(setup, 7, cache)
	expect(t.terrain_cached, "terrain from the cache")
	expect_eq(t.outcome, StationTrial.Outcome.SITED, "sited: %s" % t.summary())
	expect_eq(t.rung(), StationSiter.RUNG_FIRST, "first rung")
	expect_eq(t.result.program.structures.size(), 5, "five structures")
	var wide: StationTrial.Setup = _setup()
	wide.siting = SITING.duplicate() as SitingRules
	wide.siting.gap_m = 8.0
	var again: StationTrial = t.resite(wide)
	expect(again.terrain == t.terrain, "re-siting keeps the terrain")
	expect_eq(again.outcome, StationTrial.Outcome.SITED, "and sites")


func test_trial_reports_terrain_failure_and_unplaced_site() -> void:
	var setup: StationTrial.Setup = _setup()
	var failed: TerrainOutput = TerrainOutput.new()
	failed.ok = false
	failed.stopped_at = &"late_gate"
	failed.reasons = PackedStringArray(["no arrangement keeps every station apart"])
	var t: StationTrial = StationTrial.run(setup, 3, {setup.terrain_key(setup.recipe(), 3): failed})
	expect_eq(t.outcome, StationTrial.Outcome.TERRAIN_FAILED, "terrain failed")
	expect(t.summary().contains("late_gate") and t.summary().contains("apart"), "summary names where and why: %s" % t.summary())
	var unplaced: TerrainOutput = _shelf(&"someone_else")
	var u: StationTrial = StationTrial.run(setup, 4, {setup.terrain_key(setup.recipe(), 4): unplaced})
	expect_eq(u.outcome, StationTrial.Outcome.NOT_PLACED, "no placement for the station")


## The terrain retries as a dive does (#2435): the seed, then derived seeds. A map of the third seed tried counts
## three tries, and the summary and tally say so.
func test_terrain_retries_like_a_dive() -> void:
	var setup: StationTrial.Setup = _setup()
	var seeds: Array[int] = setup.terrain_seeds(5)
	expect_eq(seeds, DiveTerrain.seed_candidates(5), "the dive's seeds, in the dive's order")
	expect_eq(seeds[0], 5, "the trial's own seed first")
	var single: StationTrial.Setup = _setup()
	single.terrain_tries = 1
	expect_eq(single.terrain_seeds(5), [5] as Array[int], "one try takes the seed alone")
	expect(single.terrain_key(single.recipe(), 5) != setup.terrain_key(setup.recipe(), 5), "and is another terrain")
	var third: TerrainOutput = _shelf(setup.brief.id)
	third.seed_value = seeds[2]
	var t: StationTrial = StationTrial.run(setup, 5, {setup.terrain_key(setup.recipe(), 5): third})
	expect_eq(t.outcome, StationTrial.Outcome.SITED, "sited: %s" % t.summary())
	expect_eq(t.terrain_tries, 3, "the third seed tried")
	expect_eq(t.terrain_seed, seeds[2])
	expect(t.summary().contains("try 3"), "the summary says which try: %s" % t.summary())
	var tally: StationTrial.Tally = StationTrial.Tally.new()
	tally.add(t)
	tally.add(StationTrial.run(setup, 7, _cache(setup, 7)))
	expect_eq(tally.terrain_tries, {1: 1, 3: 1}, "tries counted per passing terrain")
	expect(" ".join(tally.lines()).contains("Terrain seeds tried: 1 try 1, 3 tries 1"), "and reported: %s" % "\n".join(tally.lines()))


func test_tally_counts_outcomes_and_rungs() -> void:
	var setup: StationTrial.Setup = _setup()
	var tally: StationTrial.Tally = StationTrial.Tally.new()
	tally.add(StationTrial.run(setup, 7, _cache(setup, 7)))
	tally.add(StationTrial.run(setup, 8, _cache(setup, 8)))
	var failed: TerrainOutput = TerrainOutput.new()
	failed.stopped_at = &"shallow"
	tally.add(StationTrial.run(setup, 9, {setup.terrain_key(setup.recipe(), 9): failed}))
	expect_eq(tally.trials, 3)
	expect_eq(tally.sited, 2)
	expect_eq(int(tally.outcomes.get("terrain failed", 0)), 1)
	expect_eq(int(tally.terrain_stops.get("shallow", 0)), 1)
	var total: int = 0
	var share: float = 0.0
	for r: int in range(tally.rungs.size()):
		total += tally.rungs[r]
		share += tally.rung_share(r)
	expect_eq(total, 2, "a rung per sited trial")
	expect_near(share, 1.0, 0.001, "shares add to one")
	expect(tally.lines()[0].begins_with("3 seeds"), "report starts with the seed count: %s" % tally.lines()[0])


func test_drawing_matches_the_program() -> void:
	var setup: StationTrial.Setup = _setup()
	var t: StationTrial = StationTrial.run(setup, 7, _cache(setup, 7))
	var d: StationLabDrawing = StationLabDrawing.of(t, LIBRARY, SITING)
	expect_eq(d.shapes.size(), t.result.program.structures.size(), "a shape per structure")
	expect_eq(d.approaches.size(), 1, "one dock approach")
	expect_eq(d.links.size(), t.recipe.links.size(), "a line per link")
	expect_eq(d.feature, &"chasm", "the dock's preferred feature")
	for sh: StationLabDrawing.Shape in d.shapes:
		expect(d.bounds.encloses(sh.rect), "%s inside the view" % sh.slot)
		var def: StructureDef = LIBRARY.structure(sh.structure)
		expect_near(sh.rect.get_area(), def.size_m().x * def.size_m().y, 0.01, "%s footprint area" % sh.slot)
	for k: StationLabDrawing.Link in d.links:
		if k.required:
			expect(k.routed, "a required tunnel %s-%s is routed" % [k.slot_a, k.slot_b])
			expect(k.length_m <= k.max_length_m * SITING.kit().detour_max + 0.01, "a required tunnel within its length and detour")
		expect(k.points.size() >= 2, "a line for %s-%s" % [k.slot_a, k.slot_b])
	var img: Image = d.ground_image(t.terrain)
	expect(img != null, "a ground image")
	if img != null:
		expect_eq(img.get_width(), int(d.bounds.size.x / StationLabDrawing.PIXEL_M), "a pixel a metre")
	expect(d.ground_lo < d.ground_hi, "ground range read")
	var empty: StationLabDrawing = StationLabDrawing.of(null, LIBRARY, SITING)
	expect_eq(empty.bounds.size, Vector2.ZERO, "nothing to draw without a trial")


func test_model_runs_cached_seeds_at_once_and_resites() -> void:
	var m: StationLabModel = StationLabModel.new()
	m.first_seed = 20
	m.seed_count = 2
	var setup: StationTrial.Setup = m.setup()
	for sd: int in [20, 21]:
		m.cache.merge(_cache(setup, sd))
	var finished: Array[int] = [0]
	m.run_finished.connect(func() -> void: finished[0] += 1)
	m.run()
	expect(not m.is_busy(), "no threads for cached seeds")
	expect_eq(finished[0], 1, "finished at once")
	expect_eq(m.trials.size(), 2)
	for t: StationTrial in m.trials:
		expect(t != null and t.outcome == StationTrial.Outcome.SITED, "seed sited")
	var ready: Array[int] = [0]
	m.trial_ready.connect(func(_i: int) -> void: ready[0] += 1)
	m.resite()
	expect_eq(ready[0], 2, "both re-sited")
	m.seed_count = 99
	expect_eq(m.seeds().size(), StationLabModel.MAX_SEEDS, "seed count capped")
	m.free()


func test_seed_spec_parses_ranges_and_lists() -> void:
	var seeds: Array[int] = RUNS.parse_seeds("1-3,11,31")
	expect_eq(seeds, [1, 2, 3, 11, 31] as Array[int])
