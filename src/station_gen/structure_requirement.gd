class_name StructureRequirement
extends Resource
## One kind of structure a station class needs, with its siting rules ([StationRecipeRules]).

@export var kind: StringName = &"habitat"
@export var count: int = 1
## When above zero, the count rises to house the crew: at least ceil(crew / crew_per_unit).
@export var crew_per_unit: int = 0
## An optional structure is dropped first on the fallback ladder.
@export var required: bool = true
## A terrain feature the structure must stand near (one of [constant FeatureAttractor.FEATURES]); &"" for none.
@export var needs_feature: StringName = &""
## How near (m), from the structure's centre.
@export var needs_within_m: float = 30.0
## True: the structure must stand within [member needs_within_m] of the feature. False: it prefers to, and the
## site leans toward the feature where the terrain has one, but stands anywhere when it has none.
@export var feature_required: bool = true
## Site tags preferred when picking a shell ([constant StructureDef.SITE_TAGS]).
@export var prefers_tags: Array[StringName] = []
## Keep at least [member apart_min_m] from every structure of this kind, centre to centre (m). &"" for no rule.
@export var apart_from: StringName = &""
@export var apart_min_m: float = 0.0


## How many structures of this kind a crew of [param crew] needs.
func count_for(crew: int) -> int:
	if crew_per_unit <= 0:
		return count
	return maxi(count, ceili(float(crew) / float(crew_per_unit)))
