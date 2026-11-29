class_name SiteCatalogue
extends Resource
## Every [SiteType] a dive may draw from, authored in a .tres. Problems are reported by [method validate], never
## silently accepted.

@export var types: Array[SiteType] = []


## The type with [param type_id], or null.
func find(type_id: StringName) -> SiteType:
	for t: SiteType in types:
		if t != null and t.type_id == type_id:
			return t
	return null


func has_type(type_id: StringName) -> bool:
	return find(type_id) != null


func help_types() -> Array[SiteType]:
	var out: Array[SiteType] = []
	for t: SiteType in types:
		if t != null and t.is_help():
			out.append(t)
	return out


## Types with a main-capable work option.
func main_types() -> Array[SiteType]:
	var out: Array[SiteType] = []
	for t: SiteType in types:
		if t != null and t.offers_main():
			out.append(t)
	return out


## The flags set for an instance of [param type_id]; empty for an unknown type.
func roll_states(type_id: StringName, seed_value: int) -> Array[StringName]:
	var t: SiteType = find(type_id)
	if t == null:
		push_warning("SiteCatalogue: unknown site type '%s'" % type_id)
		return []
	return t.roll_states(seed_value)


## Every problem found, as text; empty when the catalogue is sound. [param costs] is the table the work kinds must
## be in.
func validate(costs: WorkCostTable) -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	for t: SiteType in types:
		if t == null:
			out.append("null site type")
			continue
		if seen.has(t.type_id):
			out.append("duplicate site type id '%s'" % t.type_id)
		seen[t.type_id] = true
		out.append_array(t.validate())
		for o: WorkOption in t.work_options:
			if o == null:
				continue
			if costs == null or not costs.has_kind(o.kind):
				out.append("%s: work kind '%s' (option '%s') is not in the work cost table" % [t.type_id, o.kind, o.option_name])
			if o.prerequisite_kind != &"" and (costs == null or not costs.has_kind(o.prerequisite_kind)):
				out.append("%s: prerequisite kind '%s' (option '%s') is not in the work cost table" % [t.type_id, o.prerequisite_kind, o.option_name])
	if main_types().is_empty():
		out.append("no site type offers a main-capable work option")
	if help_types().is_empty():
		out.append("no site type is a help site")
	return out
