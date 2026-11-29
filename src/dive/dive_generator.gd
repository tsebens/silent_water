class_name DiveGenerator
extends RefCounted
## Builds a [DivePlan] that fills a dive size's budget from a site's [WorkOption]s. Costs are read only through the
## [WorkCostTable]. A main objective (1 to 3 steps) is chosen first, then facility problems whose flag is set, then
## side work until nothing else fits. The same inputs and seed give the same plan.

const MAX_MAIN_STEPS: int = WorkSelector.MAX_MAIN_STEPS

var _rng: RandomNumberGenerator
var _selector: WorkSelector
var _plan: DivePlan
var _remaining: int = 0


## [param flags] are the facility state flags set for this dive. An unknown size returns an empty plan.
func generate(size_name: StringName, table: WorkCostTable, seed_value: int, options: Array[WorkOption], flags: Array[StringName] = []) -> DivePlan:
	_selector = WorkSelector.new(table, seed_value, options, flags)
	_rng = RandomNumberGenerator.new()
	_rng.seed = seed_value
	_plan = DivePlan.new()
	_plan.size_name = size_name
	_plan.seed_value = seed_value
	var budget: int = table.budget_for(size_name)
	if budget == WorkCostTable.UNKNOWN:
		return _plan
	_plan.budget = budget
	_remaining = budget

	_choose_main()
	_plan.main_steps = _plan.items.size()
	# Facility problems that are on for this dive.
	for o: WorkOption in _shuffled(_selector.eligible()):
		if o.state_flag != &"" and not _plan.has_item(o.option_name):
			_try_add(o)
	# Side work: keep adding something that fits until nothing does.
	while true:
		var fits: Array[WorkOption] = []
		for o: WorkOption in _selector.eligible():
			if not _plan.has_item(o.option_name) and _chain_for(o).size() > 0:
				fits.append(o)
		if fits.is_empty():
			break
		_try_add(fits[_rng.randi_range(0, fits.size() - 1)])
	return _plan


func _is_planned(option_name: StringName) -> bool:
	return _plan.has_item(option_name)


func _choose_main() -> void:
	var candidates: Array[WorkOption] = _selector.main_candidates(_is_planned, _remaining)
	if candidates.is_empty():
		return
	_try_add(candidates[_rng.randi_range(0, candidates.size() - 1)])


func _chain_for(o: WorkOption) -> Array[WorkOption]:
	return _selector.chain_for(o, _is_planned, _remaining)


func _try_add(o: WorkOption) -> bool:
	var chain: Array[WorkOption] = _chain_for(o)
	if chain.is_empty():
		return false
	for c: WorkOption in chain:
		var cost: int = _selector.cost(c)
		_plan.items.append(c)
		_plan.costs.append(cost)
		_remaining -= cost
	return true


func _shuffled(list: Array[WorkOption]) -> Array[WorkOption]:
	var out: Array[WorkOption] = list.duplicate()
	for i: int in range(out.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var t: WorkOption = out[i]
		out[i] = out[j]
		out[j] = t
	return out
