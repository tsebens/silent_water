class_name WorkSelector
extends RefCounted
## The work-selection half of dive generation: which of one site's [WorkOption]s are eligible for its state flags,
## and the chain (prerequisites first) needed to do one within a budget. It holds no plan; the caller says what is
## already planned through a predicate and how many points remain. Used by [DiveGenerator] (one site) and
## [DiveComposer] (one selector per site instance).

const MAX_MAIN_STEPS: int = 3

var _table: WorkCostTable
var _seed: int = 0
var _options: Array[WorkOption] = []
var _flags: Array[StringName] = []


func _init(table: WorkCostTable, seed_value: int, options: Array[WorkOption], flags: Array[StringName] = []) -> void:
	_table = table
	_seed = seed_value
	_options = options
	_flags = flags


## Options whose kind is in the cost table and whose state flag (if any) is set.
func eligible() -> Array[WorkOption]:
	var out: Array[WorkOption] = []
	for o: WorkOption in _options:
		if o == null or not _table.has_kind(o.kind):
			continue
		if o.state_flag != &"" and not _flags.has(o.state_flag):
			continue
		out.append(o)
	return out


func cost(o: WorkOption) -> int:
	return _table.cost_for(o.kind, _seed)


## Eligible main-capable, unflagged options whose chain is 1 to [constant MAX_MAIN_STEPS] steps and fits.
## [param is_planned] takes an option name and returns whether it is already planned.
func main_candidates(is_planned: Callable, remaining: int) -> Array[WorkOption]:
	var out: Array[WorkOption] = []
	for o: WorkOption in eligible():
		if not o.can_be_main or o.state_flag != &"":
			continue
		var chain: Array[WorkOption] = chain_for(o, is_planned, remaining)
		if not chain.is_empty() and chain.size() <= MAX_MAIN_STEPS:
			out.append(o)
	return out


## Options to add so [param o] can be done: missing prerequisites first, then [param o]. Empty if it does not fit
## [param remaining] or a prerequisite cannot be found.
func chain_for(o: WorkOption, is_planned: Callable, remaining: int) -> Array[WorkOption]:
	var chain: Array[WorkOption] = []
	var total: int = 0
	var cur: WorkOption = o
	var guard: int = 0
	while cur != null and guard < 8:
		guard += 1
		if is_planned.call(cur.option_name):
			break
		chain.push_front(cur)
		total += cost(cur)
		if cur.prerequisite_kind == &"":
			cur = null
		else:
			cur = prerequisite(cur, is_planned)
			if cur == null:
				return []
	if cur != null:  # loop ended on a cycle or an item already planned
		if not is_planned.call(cur.option_name):
			return []
	if total > remaining:
		return []
	return chain


## The option of the required kind: one already planned, else the first of that kind in a seeded order.
func prerequisite(o: WorkOption, is_planned: Callable) -> WorkOption:
	var matches: Array[WorkOption] = []
	for p: WorkOption in eligible():
		if p.kind == o.prerequisite_kind and p != o:
			if is_planned.call(p.option_name):
				return p
			matches.append(p)
	if matches.is_empty():
		return null
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = hash([_seed, String(o.option_name)])
	return matches[r.randi_range(0, matches.size() - 1)]
