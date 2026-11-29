extends TestCase
## The composition Resources load from their presets, answer typed lookups deterministically, and the catalogue
## reports its own faults.

const CAT_PATH: String = "res://src/dive/presets/site_catalogue.tres"
const DIFF_PATH: String = "res://src/dive/presets/difficulty_table.tres"
const DENSITY_PATH: String = "res://src/dive/presets/site_density.tres"
const COSTS_PATH: String = "res://src/dive/presets/work_costs.tres"


func _cat() -> SiteCatalogue:
	return load(CAT_PATH) as SiteCatalogue


func _costs() -> WorkCostTable:
	return load(COSTS_PATH) as WorkCostTable


func _type(id: StringName, kind: StringName = &"scan", main: bool = false) -> SiteType:
	var t: SiteType = SiteType.new()
	t.type_id = id
	var o: WorkOption = WorkOption.new()
	o.option_name = StringName("%s_opt" % id)
	o.kind = kind
	o.can_be_main = main
	t.work_options = [o]
	return t


func test_catalogue_loads_and_is_sound() -> void:
	var cat: SiteCatalogue = _cat()
	expect(cat != null, "site_catalogue.tres loads")
	if cat == null:
		return
	expect_eq(cat.validate(_costs()), [] as Array[String], "shipped catalogue has no problems")
	for id: StringName in [&"sensor_array", &"drone_bay", &"air_depot", &"deterrent_pylon", &"research_station", &"junction"]:
		expect(cat.has_type(id), "has %s" % id)
	expect(not cat.main_types().is_empty(), "a main-capable type exists")
	expect(not cat.help_types().is_empty(), "a help type exists")
	expect(cat.find(&"nope") == null, "unknown type is null")


func test_state_roll_depends_only_on_seed() -> void:
	var t: SiteType = _cat().find(&"research_station")
	for s: int in 30:
		expect_eq(t.roll_states(s), t.roll_states(s), "same seed, same states")
	var saw_set: bool = false
	var saw_clear: bool = false
	for s: int in 100:
		var r: Array[StringName] = t.roll_states(s)
		saw_set = saw_set or not r.is_empty()
		saw_clear = saw_clear or r.is_empty()
		for f: StringName in r:
			expect(t.state_flags.has(f), "rolled flag is one of the type's")
	expect(saw_set and saw_clear, "weights give both outcomes")


func test_state_weight_extremes() -> void:
	var t: SiteType = _type(&"x")
	t.state_flags = [&"a", &"b"]
	t.state_weights = [1.0, 0.0]
	for s: int in 20:
		expect_eq(t.roll_states(s), [&"a"] as Array[StringName])


func test_difficulty_and_density() -> void:
	var table: DifficultyTable = load(DIFF_PATH) as DifficultyTable
	expect(table != null, "difficulty_table.tres loads")
	expect_eq(table.validate(), [] as Array[String])
	var easy: DifficultyProfile = table.profile_for(&"easy")
	var hard: DifficultyProfile = table.profile_for(&"hard")
	expect(easy.help_budget > hard.help_budget, "harder offers less help")
	expect(easy.territory_share < hard.territory_share, "harder has more apex ground")
	for s: int in 50:
		var d: float = hard.sample_depth(s)
		expect(d >= 0.0 and d <= 1.0, "depth in range")
		expect_eq(d, hard.sample_depth(s), "depth deterministic")
		expect_eq(hard.sample_depth(s, 0.2, 0.4) <= 0.4, true, "depth clamps to the type's range")
	var den: SiteDensity = load(DENSITY_PATH) as SiteDensity
	expect(den != null, "site_density.tres loads")
	expect_eq(den.validate(), [] as Array[String])
	for s: int in 50:
		var n: int = den.count_for(s)
		expect(n >= den.min_sites and n <= den.max_sites, "count in range")
		expect_eq(n, den.count_for(s))


func test_dive_request_sub_seed() -> void:
	var r: DiveRequest = DiveRequest.new()
	r.seed_value = 42
	expect_eq(r.composition_seed(), r.composition_seed())
	expect(r.composition_seed() != r.seed_value, "sub-seed differs from the dive seed")


func test_validate_reports_duplicate_ids() -> void:
	var cat: SiteCatalogue = SiteCatalogue.new()
	cat.types = [_type(&"a", &"scan", true), _type(&"a")]
	expect(_has_problem(cat.validate(_costs()), "duplicate site type id"), "duplicate reported")


func test_validate_reports_unknown_work_kind() -> void:
	var cat: SiteCatalogue = SiteCatalogue.new()
	cat.types = [_type(&"a", &"mystery_kind", true)]
	expect(_has_problem(cat.validate(_costs()), "mystery_kind"), "missing kind reported")


func test_validate_reports_bad_depth_range() -> void:
	var cat: SiteCatalogue = SiteCatalogue.new()
	var t: SiteType = _type(&"a", &"scan", true)
	t.depth_max = 1.5
	cat.types = [t]
	expect(_has_problem(cat.validate(_costs()), "depth range"), "depth range reported")
	var p: DifficultyProfile = DifficultyProfile.new()
	p.difficulty_name = &"d"
	p.depth_mean = -0.1
	expect(not p.validate().is_empty(), "profile depth outside 0 to 1 reported")


func test_validate_reports_missing_main_and_help() -> void:
	var cat: SiteCatalogue = SiteCatalogue.new()
	cat.types = [_type(&"a")]
	var problems: Array[String] = cat.validate(_costs())
	expect(_has_problem(problems, "main-capable"), "no main reported")
	expect(_has_problem(problems, "help site"), "no help reported")


func _has_problem(problems: Array[String], needle: String) -> bool:
	for p: String in problems:
		if p.contains(needle):
			return true
	return false
