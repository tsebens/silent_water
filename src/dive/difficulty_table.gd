class_name DifficultyTable
extends Resource
## The [DifficultyProfile] of each difficulty step, authored in a .tres.

@export var profiles: Array[DifficultyProfile] = []


func has_difficulty(difficulty_name: StringName) -> bool:
	return find(difficulty_name) != null


## The profile named [param difficulty_name], or null (with a warning).
func profile_for(difficulty_name: StringName) -> DifficultyProfile:
	var p: DifficultyProfile = find(difficulty_name)
	if p == null:
		push_warning("DifficultyTable: unknown difficulty '%s'" % difficulty_name)
	return p


func find(difficulty_name: StringName) -> DifficultyProfile:
	for p: DifficultyProfile in profiles:
		if p != null and p.difficulty_name == difficulty_name:
			return p
	return null


func validate() -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	for p: DifficultyProfile in profiles:
		if p == null:
			out.append("null difficulty profile")
			continue
		if seen.has(p.difficulty_name):
			out.append("duplicate difficulty '%s'" % p.difficulty_name)
		seen[p.difficulty_name] = true
		out.append_array(p.validate())
	return out
