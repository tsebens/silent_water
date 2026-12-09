class_name StationBrief
extends Resource
## What a manned station is for: the input to [method CompoundRecipe.build] (docs/station_generation.md, step 1).
## Composition fills one per station per dive; until then tests and the Station Lab make their own.

const CLASSES: Array[StringName] = [&"outpost", &"research", &"hub"]
## Mission shapes (design doc, "The shape of a facility mission"). Later steps bind them to rooms and state.
const MISSIONS: Array[StringName] = [&"restart", &"investigate", &"rescue", &"decommission", &"retrieve_data"]

## The station's id on the map; becomes [member StationEntry.id].
@export var id: StringName = &"station"
@export var station_class: StringName = &"research"
## People the station was built for.
@export var crew: int = 10
@export var mission: StringName = &"restart"
## Depth band as (deep, shallow) world y, as [member StationEntry.depth_band].
@export var depth_band: Vector2 = Vector2(-410.0, -270.0)


## Problems with the brief. Empty when fine.
func problems() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if id == &"":
		out.append("brief has no id")
	if not CLASSES.has(station_class):
		out.append("unknown class %s" % station_class)
	if not MISSIONS.has(mission):
		out.append("unknown mission %s" % mission)
	if crew < 1:
		out.append("crew must be at least 1")
	if depth_band.x > depth_band.y:
		out.append("depth band is not (deep, shallow)")
	return out
