class_name DiveSiteList
extends Resource
## The site list composition hands the terrain: one [SiteEntry] per site instance, in the order they were added.

@export var entries: Array[SiteEntry] = []


func find(instance_id: StringName) -> SiteEntry:
	for e: SiteEntry in entries:
		if e.instance_id == instance_id:
			return e
	return null


func with_role(role: SiteEntry.Role) -> Array[SiteEntry]:
	var out: Array[SiteEntry] = []
	for e: SiteEntry in entries:
		if e.role == role:
			out.append(e)
	return out


func required() -> Array[SiteEntry]:
	var out: Array[SiteEntry] = []
	for e: SiteEntry in entries:
		if e.required:
			out.append(e)
	return out
