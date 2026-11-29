class_name SiteType
extends Resource
## One kind of site a dive can contain: what the terrain must give it, the work it offers, the states it can be in,
## and what it costs as help. Composition reads these; nothing here is behaviour.

## Unique id of the type, e.g. &"sensor_array".
@export var type_id: StringName = &""
@export var display_name: String = ""

@export_group("Ground needs")
## Footprint radius in metres.
@export var footprint_radius: float = 10.0
## Largest height difference across the pad in metres.
@export var max_relief: float = 2.0
## Depth range the site may sit in, 0 (surface) to 1 (deepest).
@export_range(0.0, 1.0) var depth_min: float = 0.0
@export_range(0.0, 1.0) var depth_max: float = 1.0
## Terrain feature ids the site is drawn to (the terrain's station entry); empty for none.
@export var attractors: Array[StringName] = []

@export_group("Work and help")
## The work this site offers. Costs come from the [WorkCostTable] by kind.
@export var work_options: Array[WorkOption] = []
## Price in the help budget if this is a help site; 0 for not a help site.
@export var help_cost: int = 0
## Most instances in one dive; 0 for no limit.
@export var max_per_dive: int = 0

@export_group("States")
## State flags this type can have (e.g. &"power_off"). Parallel to [member state_weights].
@export var state_flags: Array[StringName] = []
## Chance 0 to 1 that the flag at the same index is set. Each flag is rolled independently.
@export var state_weights: Array[float] = []


func is_help() -> bool:
	return help_cost > 0


func has_work() -> bool:
	return not work_options.is_empty()


func offers_main() -> bool:
	for o: WorkOption in work_options:
		if o != null and o.can_be_main:
			return true
	return false


## The flags set for one instance. Depends only on [param seed_value] and this type.
func roll_states(seed_value: int) -> Array[StringName]:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([seed_value, String(type_id)])
	var out: Array[StringName] = []
	for i: int in state_flags.size():
		var w: float = state_weights[i] if i < state_weights.size() else 0.0
		# Always draw, so one flag's weight never shifts another's roll.
		if rng.randf() < w:
			out.append(state_flags[i])
	return out


## Problems with this type alone (see [method SiteCatalogue.validate] for the table-dependent ones).
func validate() -> Array[String]:
	var out: Array[String] = []
	var id: String = String(type_id)
	if type_id == &"":
		out.append("site type has an empty type_id")
	if depth_min < 0.0 or depth_max > 1.0 or depth_min > depth_max:
		out.append("%s: depth range %.2f to %.2f is not inside 0 to 1" % [id, depth_min, depth_max])
	if footprint_radius <= 0.0:
		out.append("%s: footprint_radius must be positive" % id)
	if max_relief < 0.0:
		out.append("%s: max_relief is negative" % id)
	if help_cost < 0 or max_per_dive < 0:
		out.append("%s: help_cost and max_per_dive may not be negative" % id)
	if state_flags.size() != state_weights.size():
		out.append("%s: %d state flags but %d weights" % [id, state_flags.size(), state_weights.size()])
	for w: float in state_weights:
		if w < 0.0 or w > 1.0:
			out.append("%s: state weight %.2f is outside 0 to 1" % [id, w])
	var seen: Dictionary = {}
	for o: WorkOption in work_options:
		if o == null:
			out.append("%s: null work option" % id)
		elif seen.has(o.option_name):
			out.append("%s: duplicate work option '%s'" % [id, o.option_name])
		else:
			seen[o.option_name] = true
	return out
