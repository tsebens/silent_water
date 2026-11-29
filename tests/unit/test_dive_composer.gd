extends TestCase
## DiveComposer: a main objective and side work across site instances, deterministic, within budget.

const COSTS_PATH: String = "res://src/dive/presets/work_costs.tres"
const SIZES_PATH: String = "res://src/dive/presets/dive_sizes.tres"
const DIFF_PATH: String = "res://src/dive/presets/difficulty_table.tres"
const DENSITY_PATH: String = "res://src/dive/presets/site_density.tres"
const CAT_PATH: String = "res://src/dive/presets/site_catalogue.tres"


func _table() -> WorkCostTable:
	var t: WorkCostTable = load(COSTS_PATH) as WorkCostTable
	t.sizes = (load(SIZES_PATH) as WorkCostTable).sizes
	return t


func _cat() -> SiteCatalogue:
	return load(CAT_PATH) as SiteCatalogue


func _req(seed_value: int, size: StringName = &"large") -> DiveRequest:
	var r: DiveRequest = DiveRequest.new()
	r.seed_value = seed_value
	r.size_name = size
	return r


func _compose(seed_value: int, size: StringName = &"large", bias: float = 0.6, cat: SiteCatalogue = null) -> DivePlan:
	var c: DiveComposer = DiveComposer.new()
	c.reuse_bias = bias
	return c.compose(_req(seed_value, size), cat if cat != null else _cat(), _table())


func _site(plan: DivePlan, id: StringName) -> SiteInstance:
	for s: SiteInstance in plan.sites:
		if s.instance_id == id:
			return s
	return null


func test_same_request_same_plan() -> void:
	var a: DivePlan = _compose(5)
	var b: DivePlan = _compose(5)
	expect_eq(a.names(), b.names())
	expect_eq(a.costs, b.costs)
	expect_eq(a.item_sites, b.item_sites)
	var differs: bool = false
	for s: int in range(6, 30):
		if _compose(s).item_sites != a.item_sites or _compose(s).names() != a.names():
			differs = true
	expect(differs, "another seed gives another plan")


func test_main_objective_and_budget() -> void:
	for size: StringName in [&"light", &"medium", &"large"]:
		for s: int in 40:
			var plan: DivePlan = _compose(s, size)
			expect(plan.main_steps >= 1 and plan.main_steps <= 3, "%s seed %d main steps %d" % [size, s, plan.main_steps])
			expect(plan.total_cost() <= plan.budget, "%s seed %d within budget" % [size, s])
			expect_eq(plan.items.size(), plan.item_sites.size())
			if plan.main_steps >= 1:
				expect(plan.items[plan.main_steps - 1].can_be_main, "last main step is the objective")
				for i: int in plan.main_steps:
					expect_eq(plan.item_sites[i], plan.item_sites[0], "main chain on one site instance")


func test_prerequisites_first_on_same_instance() -> void:
	for s: int in 40:
		var plan: DivePlan = _compose(s)
		for i: int in plan.items.size():
			var o: WorkOption = plan.items[i]
			if o.prerequisite_kind == &"":
				continue
			var found: bool = false
			for j: int in i:
				if plan.items[j].kind == o.prerequisite_kind and plan.item_sites[j] == plan.item_sites[i]:
					found = true
			expect(found, "seed %d: %s has its %s earlier on the same instance" % [s, o.option_name, o.prerequisite_kind])


func test_sites_without_work_cost_nothing_and_counts_respected() -> void:
	for s: int in 40:
		var plan: DivePlan = _compose(s)
		var by_type: Dictionary = {}
		for inst: SiteInstance in plan.sites:
			expect(plan.item_sites.has(inst.instance_id), "seed %d: %s carries work" % [s, inst.instance_id])
			by_type[inst.type_id] = int(by_type.get(inst.type_id, 0)) + 1
		for id: StringName in by_type:
			var t: SiteType = _cat().find(id)
			if t.max_per_dive > 0:
				expect(by_type[id] <= t.max_per_dive, "seed %d: %s count %d" % [s, id, by_type[id]])


func test_flagged_options_only_when_rolled() -> void:
	var saw_flagged: bool = false
	for s: int in 60:
		var plan: DivePlan = _compose(s)
		for i: int in plan.items.size():
			var o: WorkOption = plan.items[i]
			if o.state_flag == &"":
				continue
			saw_flagged = true
			var inst: SiteInstance = _site(plan, plan.item_sites[i])
			expect(inst.states.has(o.state_flag), "seed %d: %s needs %s rolled" % [s, o.option_name, o.state_flag])
	expect(saw_flagged, "some dive has a flagged item")


func test_reuse_bias_reduces_site_count() -> void:
	var low: float = 0.0
	var high: float = 0.0
	for s: int in 100:
		low += _compose(s, &"large", 0.0).working_site_count()
		high += _compose(s, &"large", 1.0).working_site_count()
	expect(high < low, "bias 1 gives fewer sites (%.2f) than bias 0 (%.2f)" % [high / 100.0, low / 100.0])


func test_unknown_size_gives_empty_plan() -> void:
	var plan: DivePlan = _compose(1, &"huge")
	expect_eq(plan.items.size(), 0)
	expect_eq(plan.sites.size(), 0)


func _full(seed_value: int, size: StringName = &"large", difficulty: StringName = &"standard") -> DivePlan:
	var r: DiveRequest = _req(seed_value, size)
	r.difficulty_name = difficulty
	return DiveComposer.new().compose(r, _cat(), _table(), load(DIFF_PATH) as DifficultyTable, load(DENSITY_PATH) as SiteDensity)


func test_help_within_help_budget_and_separate_from_work() -> void:
	var diffs: DifficultyTable = load(DIFF_PATH) as DifficultyTable
	for d: StringName in [&"easy", &"standard", &"hard"]:
		for s: int in 40:
			var plan: DivePlan = _full(s, &"large", d)
			expect_eq(plan.help_budget, diffs.find(d).help_budget)
			expect(plan.total_help_cost() <= plan.help_budget, "%s seed %d help within budget" % [d, s])
			expect(plan.total_cost() <= plan.budget, "work within work budget")
			expect_eq(plan.help_sites.size(), plan.help_costs.size())
			for id: StringName in plan.help_sites:
				expect(not plan.item_sites.has(id), "help site %s carries no work" % id)
			var work_only: DivePlan = DiveComposer.new().compose(_req(s), _cat(), _table())
			if d == &"standard":
				expect_eq(plan.names(), work_only.names(), "help does not change the work")


func test_density_count() -> void:
	var dens: SiteDensity = load(DENSITY_PATH) as SiteDensity
	var saw_empty: bool = false
	for s: int in 60:
		var plan: DivePlan = _full(s)
		var target: int = dens.count_for(plan.seed_value)
		var carrying: int = plan.working_site_count() + plan.help_sites.size()
		var empties: int = plan.site_list.with_role(SiteEntry.Role.EMPTY).size()
		saw_empty = saw_empty or empties > 0
		if carrying >= target:
			expect_eq(empties, 0, "seed %d: no empty sites when work and help reach density" % s)
			expect_eq(plan.sites.size(), carrying)
		else:
			expect_eq(plan.sites.size(), target, "seed %d: total equals density" % s)
		expect_eq(plan.site_list.entries.size(), plan.sites.size())
		var by_type: Dictionary = {}
		for inst: SiteInstance in plan.sites:
			by_type[inst.type_id] = int(by_type.get(inst.type_id, 0)) + 1
		for id: StringName in by_type:
			var t: SiteType = _cat().find(id)
			if t.max_per_dive > 0:
				expect(by_type[id] <= t.max_per_dive, "seed %d: %s count limit" % [s, id])
	expect(saw_empty, "some dive has empty sites")


func test_depth_bands_in_type_range_and_harder_is_deeper() -> void:
	var sums: Dictionary = {}
	for d: StringName in [&"easy", &"standard", &"hard"]:
		var total: float = 0.0
		var n: int = 0
		for s: int in 100:
			for e: SiteEntry in _full(s, &"large", d).site_list.entries:
				var t: SiteType = _cat().find(e.type_id)
				expect(e.depth_band_min >= t.depth_min and e.depth_band_max <= t.depth_max, "%s band inside type range" % e.instance_id)
				expect(e.depth >= e.depth_band_min and e.depth <= e.depth_band_max, "depth inside its band")
				total += e.depth
				n += 1
		sums[d] = total / float(n)
	expect(sums[&"easy"] < sums[&"standard"] and sums[&"standard"] < sums[&"hard"], "mean depth rises with difficulty: %s" % [sums])


func test_only_main_sites_required_and_entry_fields() -> void:
	for s: int in 40:
		var plan: DivePlan = _full(s)
		var main_site: StringName = plan.item_sites[0] if plan.main_steps > 0 else &""
		for e: SiteEntry in plan.site_list.entries:
			expect_eq(e.required, e.instance_id == main_site, "seed %d: %s required flag" % [s, e.instance_id])
			var t: SiteType = _cat().find(e.type_id)
			expect_eq(e.footprint_radius, t.footprint_radius)
			expect_eq(e.max_relief, t.max_relief)
			if e.role == SiteEntry.Role.HELP:
				expect(plan.help_sites.has(e.instance_id))


func test_digest_for_fixed_requests() -> void:
	expect_eq(_full(1).digest(), _full(1).digest(), "digest is repeatable")
	expect(_full(1).digest() != _full(2).digest(), "digest differs between seeds")
	var got: Array[String] = []
	for s: int in [1, 2, 3]:
		got.append(_full(s).digest())
	expect_eq(got, EXPECTED_DIGESTS, "digests of fixed requests; update only for an intended change")


const EXPECTED_DIGESTS: Array[String] = ["0bf1472ee62212b2", "512cfd8d2a86f4bf", "6a310f79b5db2e56"]
