class_name DivePlan
extends Resource
## The result of [DiveGenerator]: the chosen work in order (a prerequisite always before what needs it), what it
## costs in total and what is left of the budget.

@export var size_name: StringName = &""
@export var seed_value: int = 0
@export var budget: int = 0
## Chosen work, in order. Parallel to [member costs].
@export var items: Array[WorkOption] = []
@export var costs: PackedInt32Array = PackedInt32Array()
## Steps in the main objective (its prerequisites and itself); they are the first items. 0 if none fit.
@export var main_steps: int = 0
## The sites in the dive, in the order they were added. Empty for a plan from [DiveGenerator].
@export var sites: Array[SiteInstance] = []
## The instance id each item belongs to. Parallel to [member items]; empty for a plan from [DiveGenerator].
@export var item_sites: Array[StringName] = []
## Help sites bought from the help budget, as instance ids. Parallel to [member help_costs]. They carry no items.
@export var help_sites: Array[StringName] = []
@export var help_costs: PackedInt32Array = PackedInt32Array()
@export var help_budget: int = 0
## One entry per site instance for the terrain. Null when the plan came from stages 1 and 2 only.
@export var site_list: DiveSiteList = null


func total_cost() -> int:
	var sum: int = 0
	for c: int in costs:
		sum += c
	return sum


func leftover() -> int:
	return budget - total_cost()


func has_item(option_name: StringName) -> bool:
	return index_of(option_name) >= 0


func index_of(option_name: StringName) -> int:
	for i: int in items.size():
		if items[i].option_name == option_name:
			return i
	return -1


## Names of the items in order, for comparing plans.
func names() -> Array[StringName]:
	var out: Array[StringName] = []
	for o: WorkOption in items:
		out.append(o.option_name)
	return out


## Distinct sites that carry at least one item.
func working_site_count() -> int:
	var seen: Dictionary = {}
	for id: StringName in item_sites:
		seen[id] = true
	return seen.size()


func total_help_cost() -> int:
	var sum: int = 0
	for c: int in help_costs:
		sum += c
	return sum


## A short hash of everything the composer decided, so a change in behaviour changes the digest.
func digest() -> String:
	var parts: PackedStringArray = PackedStringArray()
	parts.append("%s|%d|%d|%d|%d" % [size_name, seed_value, budget, main_steps, help_budget])
	for i: int in items.size():
		parts.append("i:%s:%d:%s" % [items[i].option_name, costs[i], item_sites[i] if i < item_sites.size() else ""])
	for s: SiteInstance in sites:
		parts.append("s:%s:%s:%s" % [s.instance_id, s.type_id, ",".join(PackedStringArray(s.states))])
	for i: int in help_sites.size():
		parts.append("h:%s:%d" % [help_sites[i], help_costs[i]])
	if site_list != null:
		for e: SiteEntry in site_list.entries:
			parts.append("e:%s:%s:%d:%.3f:%.3f:%.3f" % [e.instance_id, e.role_name(), 1 if e.required else 0, e.depth, e.depth_band_min, e.depth_band_max])
	return "\n".join(parts).sha256_text().substr(0, 16)
