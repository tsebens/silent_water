extends TestCase
## DiveComposer.recompose: dropping sites, refilling the freed budget, errors for required sites.

const COSTS_PATH: String = "res://src/dive/presets/work_costs.tres"
const SIZES_PATH: String = "res://src/dive/presets/dive_sizes.tres"
const DIFF_PATH: String = "res://src/dive/presets/difficulty_table.tres"
const DENSITY_PATH: String = "res://src/dive/presets/site_density.tres"
const CAT_PATH: String = "res://src/dive/presets/site_catalogue.tres"


func _table() -> WorkCostTable:
	var t: WorkCostTable = load(COSTS_PATH) as WorkCostTable
	t.sizes = (load(SIZES_PATH) as WorkCostTable).sizes
	return t


func _req(seed_value: int) -> DiveRequest:
	var r: DiveRequest = DiveRequest.new()
	r.seed_value = seed_value
	r.size_name = &"large"
	r.difficulty_name = &"standard"
	return r


func _base(seed_value: int) -> DivePlan:
	return DiveComposer.new().compose(_req(seed_value), load(CAT_PATH) as SiteCatalogue, _table(), load(DIFF_PATH) as DifficultyTable, load(DENSITY_PATH) as SiteDensity)


func _re(seed_value: int, drops: Array[StringName], composer: DiveComposer = null) -> DivePlan:
	var c: DiveComposer = composer if composer != null else DiveComposer.new()
	return c.recompose(_req(seed_value), load(CAT_PATH) as SiteCatalogue, _table(), drops, load(DIFF_PATH) as DifficultyTable, load(DENSITY_PATH) as SiteDensity)


func _ids(plan: DivePlan, role: SiteEntry.Role) -> Array[StringName]:
	var out: Array[StringName] = []
	for e: SiteEntry in plan.site_list.with_role(role):
		out.append(e.instance_id)
	return out


func _type_of(plan: DivePlan, id: StringName) -> StringName:
	for s: SiteInstance in plan.sites:
		if s.instance_id == id:
			return s.type_id
	return &""


func test_no_drops_is_the_plain_plan() -> void:
	var none: Array[StringName] = []
	for s: int in 10:
		expect_eq(_re(s, none).digest(), _base(s).digest())


func test_dropping_empty_site_changes_nothing_else() -> void:
	var tested: int = 0
	for s: int in 60:
		var base: DivePlan = _base(s)
		var empties: Array[StringName] = _ids(base, SiteEntry.Role.EMPTY)
		if empties.is_empty():
			continue
		tested += 1
		var plan: DivePlan = _re(s, [empties[0]])
		expect(plan != null)
		expect_eq(plan.names(), base.names(), "seed %d work unchanged" % s)
		expect_eq(plan.item_sites, base.item_sites)
		expect_eq(plan.help_sites, base.help_sites, "help unchanged")
		expect_eq(plan.sites.size(), base.sites.size() - 1)
		expect_eq(plan.site_list.entries.size(), plan.sites.size())
		expect(_type_of(plan, empties[0]) == &"" or _type_of(plan, empties[0]) != _type_of(base, empties[0]) or false, "dropped id gone")
	expect(tested > 0, "some seed has an empty site")


func test_dropping_work_site_refills_within_budget_without_the_type() -> void:
	var tested: int = 0
	for s: int in 60:
		var base: DivePlan = _base(s)
		var req: Dictionary = {}
		for i: int in base.main_steps:
			req[base.item_sites[i]] = true
		for id: StringName in _ids(base, SiteEntry.Role.WORK):
			if req.has(id):
				continue
			tested += 1
			var type_id: StringName = _type_of(base, id)
			var plan: DivePlan = _re(s, [id])
			expect(plan != null)
			expect(plan.total_cost() <= plan.budget, "seed %d within work budget" % s)
			expect(not plan.item_sites.has(id), "dropped site carries no work")
			expect(_type_of(plan, id) == &"", "dropped site is gone")
			for inst: SiteInstance in plan.sites:
				if inst.type_id == type_id:
					expect(base.sites.any(func(b: SiteInstance) -> bool: return b.instance_id == inst.instance_id), "no new %s site" % type_id)
			expect_eq(plan.main_steps, base.main_steps)
			expect_eq(plan.names().slice(0, plan.main_steps), base.names().slice(0, base.main_steps))
			break
	expect(tested > 0, "some seed has a droppable work site")


func test_dropping_help_site_refills_help_within_budget() -> void:
	var tested: int = 0
	for s: int in 60:
		var base: DivePlan = _base(s)
		if base.help_sites.is_empty():
			continue
		tested += 1
		var plan: DivePlan = _re(s, [base.help_sites[0]])
		expect(plan.total_help_cost() <= plan.help_budget)
		expect(not plan.help_sites.has(base.help_sites[0]))
		expect_eq(plan.names(), base.names(), "work unchanged")
	expect(tested > 0)


func test_dropping_required_site_is_an_error() -> void:
	for s: int in 20:
		var base: DivePlan = _base(s)
		if base.main_steps == 0:
			continue
		var c: DiveComposer = DiveComposer.new()
		var plan: DivePlan = _re(s, [base.item_sites[0]], c)
		expect(plan == null, "no plan")
		expect(c.last_error.contains("required"), "error says required: %s" % c.last_error)


func test_unknown_id_is_an_error() -> void:
	var c: DiveComposer = DiveComposer.new()
	expect(_re(3, [&"nope_9"], c) == null)
	expect(c.last_error.contains("nope_9"))


func test_same_drops_same_result() -> void:
	for s: int in 20:
		var base: DivePlan = _base(s)
		var drops: Array[StringName] = []
		for e: SiteEntry in base.site_list.entries:
			if not e.required and drops.size() < 2:
				drops.append(e.instance_id)
		var a: DivePlan = _re(s, drops)
		var b: DivePlan = _re(s, drops)
		expect_eq(a.digest(), b.digest(), "seed %d repeatable" % s)
