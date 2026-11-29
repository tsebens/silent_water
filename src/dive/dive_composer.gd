class_name DiveComposer
extends RefCounted
## Composition: a main objective at one site, side work across new and existing sites, help sites from the help
## budget, empty sites up to the density count, then a depth band for each site; all drawn from the request's
## composition sub-seed. Sites cost nothing for existing; only work costs points. Stages 3 to 6 run only when a
## [DifficultyTable] and [SiteDensity] are passed.
## The same request, catalogue and cost table give the same [DivePlan].

## Chance 0 to 1 that each side-work step stays at a site already in the dive rather than opening a new one.
## Raising it gathers the work at fewer sites.
var reuse_bias: float = 0.6

## Half-width of the depth band around a site's drawn depth.
const DEPTH_BAND: float = 0.05

var _catalogue: SiteCatalogue
var _table: WorkCostTable
var _seed: int = 0
var _rng: RandomNumberGenerator
var _plan: DivePlan
var _remaining: int = 0
var _selectors: Dictionary = {}  # instance id -> WorkSelector
var _planned: Dictionary = {}  # "instance|option" -> true
var _counts: Dictionary = {}  # type id -> instances so far
var _help_remaining: int = 0
var _roles: Dictionary = {}  # instance id -> SiteEntry.Role
var _excluded: Dictionary = {}  # type id -> true; types that a recomposition may not add again

## Why the last [method recompose] returned null; empty after a success.
var last_error: String = ""


func compose(request: DiveRequest, catalogue: SiteCatalogue, table: WorkCostTable, difficulties: DifficultyTable = null, density: SiteDensity = null) -> DivePlan:
	_catalogue = catalogue
	_table = table
	_seed = request.composition_seed()
	_rng = RandomNumberGenerator.new()
	_rng.seed = _seed
	_selectors = {}
	_planned = {}
	_counts = {}
	_roles = {}
	_excluded = {}
	_plan = DivePlan.new()
	_plan.size_name = request.size_name
	_plan.seed_value = _seed
	var budget: int = table.budget_for(request.size_name)
	if budget == WorkCostTable.UNKNOWN:
		return _plan
	_plan.budget = budget
	_remaining = budget

	_choose_main()
	_plan.main_steps = _plan.items.size()
	_side_work()
	var profile: DifficultyProfile = difficulties.find(request.difficulty_name) if difficulties != null else null
	if profile != null:
		_help_remaining = profile.help_budget
		_plan.help_budget = profile.help_budget
		_help_sites()
	if density != null:
		_empty_sites(density.count_for(_seed))
	_build_site_list(profile)
	return _plan


## Recomposition: compose as [method compose] does, then drop the sites in [param drops] (instance ids the map could
## not place) with their work or help, and refill the freed work and help budget from the same sub-seed. Empty sites
## are dropped first. The types of the dropped sites are not added again, so the refill never puts the same type back
## in the slot. Density is not refilled: a dropped empty site simply goes.
## Returns null and sets [member last_error] if an id is unknown or names a required site (the main objective's); the
## constructor then takes a new terrain seed instead.
func recompose(request: DiveRequest, catalogue: SiteCatalogue, table: WorkCostTable, drops: Array[StringName], difficulties: DifficultyTable = null, density: SiteDensity = null) -> DivePlan:
	last_error = ""
	var plan: DivePlan = compose(request, catalogue, table, difficulties, density)
	if table.budget_for(request.size_name) == WorkCostTable.UNKNOWN:
		last_error = "unknown dive size '%s'" % request.size_name
		return null
	var required: Dictionary = {}
	for i: int in plan.main_steps:
		required[plan.item_sites[i]] = true
	var ids: Dictionary = {}
	for inst: SiteInstance in plan.sites:
		ids[inst.instance_id] = inst
	var unique: Array[StringName] = []
	for id: StringName in drops:
		if not ids.has(id):
			last_error = "cannot drop '%s': no such site in this plan" % id
			return null
		if required.has(id):
			last_error = "cannot drop '%s': it is a required site (main objective); take a new terrain seed" % id
			return null
		if not unique.has(id):
			unique.append(id)
	if unique.is_empty():
		return plan
	# Empty sites first, then the rest, each in the order given.
	var ordered: Array[StringName] = []
	for id: StringName in unique:
		if not plan.item_sites.has(id) and not plan.help_sites.has(id):
			ordered.append(id)
	for id: StringName in unique:
		if not ordered.has(id):
			ordered.append(id)
	for id: StringName in ordered:
		_drop(ids[id] as SiteInstance)
	var key: Array = [_seed, "recompose"]
	var sorted_ids: Array = unique.duplicate()
	sorted_ids.sort()
	key.append_array(sorted_ids)
	_rng.seed = hash(key)
	_side_work()
	var profile: DifficultyProfile = difficulties.find(request.difficulty_name) if difficulties != null else null
	if profile != null:
		_help_sites()
	_build_site_list(profile)
	return _plan


## Removes [param inst], its items and its help purchase, and gives their cost back to the budgets.
func _drop(inst: SiteInstance) -> void:
	var id: StringName = inst.instance_id
	var i: int = 0
	while i < _plan.items.size():
		if _plan.item_sites[i] == id:
			_remaining += _plan.costs[i]
			_planned.erase(_key(id, _plan.items[i].option_name))
			_plan.items.remove_at(i)
			_plan.costs.remove_at(i)
			_plan.item_sites.remove_at(i)
		else:
			i += 1
	var h: int = _plan.help_sites.find(id)
	if h >= 0:
		_help_remaining += _plan.help_costs[h]
		_plan.help_sites.remove_at(h)
		_plan.help_costs.remove_at(h)
	_roles.erase(id)
	_selectors.erase(id)
	_plan.sites.erase(inst)
	_excluded[inst.type_id] = true


## Stage 3: new help sites, each at its type's help cost, until none fits the help budget. They carry no work.
func _help_sites() -> void:
	while true:
		var types: Array[SiteType] = []
		for t: SiteType in _catalogue.help_types():
			if _type_open(t) and t.help_cost <= _help_remaining:
				types.append(t)
		if types.is_empty():
			return
		var t: SiteType = types[_rng.randi_range(0, types.size() - 1)]
		var inst: SiteInstance = _add_site(t)
		_roles[inst.instance_id] = SiteEntry.Role.HELP
		_plan.help_sites.append(inst.instance_id)
		_plan.help_costs.append(t.help_cost)
		_help_remaining -= t.help_cost


## Stage 4: sites with nothing to do until the map holds [param target]. Work and help are never cut for it.
func _empty_sites(target: int) -> void:
	while _plan.sites.size() < target:
		var types: Array[SiteType] = []
		for t: SiteType in _catalogue.types:
			if t != null and _type_open(t):
				types.append(t)
		if types.is_empty():
			return
		_add_site(types[_rng.randi_range(0, types.size() - 1)])


## Stages 5 and 6: a depth band per instance, then the list the terrain reads.
func _build_site_list(profile: DifficultyProfile) -> void:
	var list: DiveSiteList = DiveSiteList.new()
	var required: Dictionary = {}
	for i: int in _plan.main_steps:
		required[_plan.item_sites[i]] = true
	for inst: SiteInstance in _plan.sites:
		var t: SiteType = _catalogue.find(inst.type_id)
		var e: SiteEntry = SiteEntry.new()
		e.instance_id = inst.instance_id
		e.type_id = inst.type_id
		e.required = required.has(inst.instance_id)
		if _plan.item_sites.has(inst.instance_id):
			e.role = SiteEntry.Role.WORK
		else:
			e.role = _roles.get(inst.instance_id, SiteEntry.Role.EMPTY)
		e.footprint_radius = t.footprint_radius
		e.max_relief = t.max_relief
		e.attractors = t.attractors.duplicate()
		if profile != null:
			e.depth = profile.sample_depth(hash([_seed, String(inst.instance_id)]), t.depth_min, t.depth_max)
		else:
			e.depth = (t.depth_min + t.depth_max) * 0.5
		e.depth_band_min = clampf(e.depth - DEPTH_BAND, t.depth_min, t.depth_max)
		e.depth_band_max = clampf(e.depth + DEPTH_BAND, t.depth_min, t.depth_max)
		list.entries.append(e)
	_plan.site_list = list


## Stage 1: a main-capable type whose chain is 1 to 3 steps and fits; its instance rolls its states.
func _choose_main() -> void:
	var candidates: Array[Array] = []  # [SiteType, WorkOption] pairs, per type in catalogue order
	var types: Array[SiteType] = []
	for t: SiteType in _catalogue.main_types():
		if _type_open(t):
			types.append(t)
	# Probe each type on a throwaway instance id to learn whether it can offer a main objective.
	for t: SiteType in types:
		var sel: WorkSelector = _selector_for(t, &"probe", _roll(t, &"probe"))
		if not sel.main_candidates(_never, _remaining).is_empty():
			candidates.append([t])
	_selectors.erase(&"probe")
	if candidates.is_empty():
		return
	var t: SiteType = candidates[_rng.randi_range(0, candidates.size() - 1)][0]
	var inst: SiteInstance = _add_site(t)
	var sel: WorkSelector = _selectors[inst.instance_id]
	var opts: Array[WorkOption] = sel.main_candidates(_planned_check(inst.instance_id), _remaining)
	if opts.is_empty():
		return  # states differ from the probe's; nothing main fits this instance
	_add_work(inst, opts[_rng.randi_range(0, opts.size() - 1)])


## Stage 2: add work at a site already in the dive or at a new one until nothing fits the budget.
func _side_work() -> void:
	# Facility problems first, as the generator does: a set flag is a line item when it fits.
	for inst: SiteInstance in _plan.sites.duplicate():
		_add_problems(inst)
	var guard: int = 0
	while guard < 500:
		guard += 1
		var use_existing: bool = _rng.randf() < reuse_bias
		var added: bool = false
		if use_existing:
			added = _add_at_existing()
			if not added:
				added = _add_at_new()
		else:
			added = _add_at_new()
			if not added:
				added = _add_at_existing()
		if not added:
			break


func _add_at_existing() -> bool:
	var picks: Array[Array] = []  # [SiteInstance, WorkOption]
	for inst: SiteInstance in _plan.sites:
		for o: WorkOption in _fitting(inst):
			picks.append([inst, o])
	if picks.is_empty():
		return false
	var p: Array = picks[_rng.randi_range(0, picks.size() - 1)]
	return _try_add(p[0], p[1])


func _add_at_new() -> bool:
	var types: Array[SiteType] = []
	for t: SiteType in _catalogue.types:
		if t != null and t.has_work() and _type_open(t) and _type_can_fit(t):
			types.append(t)
	while not types.is_empty():
		var k: int = _rng.randi_range(0, types.size() - 1)
		var t: SiteType = types[k]
		types.remove_at(k)
		var inst: SiteInstance = _add_site(t)
		_add_problems(inst)
		var fits: Array[WorkOption] = _fitting(inst)
		if _plan.item_sites.has(inst.instance_id) or (not fits.is_empty() and _try_add(inst, fits[_rng.randi_range(0, fits.size() - 1)])):
			return true
		_remove_site(inst)  # a site with no work added is not kept
	return false


## Flagged options of [param inst] that its rolled states switched on: facility problems, line items when they fit.
func _add_problems(inst: SiteInstance) -> void:
	var sel: WorkSelector = _selectors[inst.instance_id]
	for o: WorkOption in _shuffled(sel.eligible()):
		if o.state_flag != &"" and not _is_planned(inst.instance_id, o.option_name):
			_try_add(inst, o)


## Whether a fresh instance of [param t] has unflagged work that fits now.
func _type_can_fit(t: SiteType) -> bool:
	var none: Array[StringName] = []
	var sel: WorkSelector = WorkSelector.new(_table, _seed, t.work_options, none)
	for o: WorkOption in sel.eligible():
		if not sel.chain_for(o, _never, _remaining).is_empty():
			return true
	return false


func _fitting(inst: SiteInstance) -> Array[WorkOption]:
	var sel: WorkSelector = _selectors[inst.instance_id]
	var check: Callable = _planned_check(inst.instance_id)
	var out: Array[WorkOption] = []
	for o: WorkOption in sel.eligible():
		if not check.call(o.option_name) and not sel.chain_for(o, check, _remaining).is_empty():
			out.append(o)
	return out


func _try_add(inst: SiteInstance, o: WorkOption) -> bool:
	var sel: WorkSelector = _selectors[inst.instance_id]
	var chain: Array[WorkOption] = sel.chain_for(o, _planned_check(inst.instance_id), _remaining)
	if chain.is_empty():
		return false
	for c: WorkOption in chain:
		_add_item(inst, c, sel.cost(c))
	return true


func _add_work(inst: SiteInstance, o: WorkOption) -> void:
	_try_add(inst, o)


func _add_item(inst: SiteInstance, o: WorkOption, cost: int) -> void:
	_plan.items.append(o)
	_plan.costs.append(cost)
	_plan.item_sites.append(inst.instance_id)
	_planned[_key(inst.instance_id, o.option_name)] = true
	_remaining -= cost


func _add_site(t: SiteType) -> SiteInstance:
	var n: int = int(_counts.get(t.type_id, 0))
	var id: StringName = StringName("%s_%d" % [t.type_id, n])
	_counts[t.type_id] = n + 1
	var inst: SiteInstance = SiteInstance.new()
	inst.instance_id = id
	inst.type_id = t.type_id
	inst.states = _roll(t, id)
	_plan.sites.append(inst)
	_selector_for(t, id, inst.states)
	return inst


func _remove_site(inst: SiteInstance) -> void:
	_plan.sites.erase(inst)
	_selectors.erase(inst.instance_id)
	_counts[inst.type_id] = int(_counts.get(inst.type_id, 1)) - 1


func _roll(t: SiteType, id: StringName) -> Array[StringName]:
	return t.roll_states(hash([_seed, String(id)]))


func _selector_for(t: SiteType, id: StringName, states: Array[StringName]) -> WorkSelector:
	var sel: WorkSelector = WorkSelector.new(_table, _seed, t.work_options, states)
	_selectors[id] = sel
	return sel


## Whether the count limit still allows another instance of [param t].
func _type_open(t: SiteType) -> bool:
	if _excluded.has(t.type_id):
		return false
	return t.max_per_dive <= 0 or int(_counts.get(t.type_id, 0)) < t.max_per_dive


func _key(instance_id: StringName, option_name: StringName) -> String:
	return "%s|%s" % [instance_id, option_name]


func _is_planned(instance_id: StringName, option_name: StringName) -> bool:
	return _planned.has(_key(instance_id, option_name))


func _planned_check(instance_id: StringName) -> Callable:
	return func(option_name: StringName) -> bool: return _is_planned(instance_id, option_name)


func _never(_option_name: StringName) -> bool:
	return false


func _shuffled(list: Array[WorkOption]) -> Array[WorkOption]:
	var out: Array[WorkOption] = list.duplicate()
	for i: int in range(out.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var t: WorkOption = out[i]
		out[i] = out[j]
		out[j] = t
	return out
