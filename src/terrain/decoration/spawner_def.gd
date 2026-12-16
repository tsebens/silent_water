@tool
class_name SpawnerDef
extends DecorationDef
## A [DecorationDef] whose entry places a spawner node instead of drawn props. The spawner owns its creatures:
## how many, where they start and how far they roam from the placement point.

## Most creatures one spawner places.
@export var creature_count: int = 12
## Radius (m) around the placement point that the creatures stay inside.
@export var roam_radius: float = 20.0
## Vertical roam limit as world y (metres): creatures never go above [member roam_y_max] or below [member roam_y_min].
## Set by pelagic entries to their band's range. Unset (max not above min) leaves roam as it was. Clamps y only.
@export var roam_y_min: float = 0.0
@export var roam_y_max: float = 0.0


func _init() -> void:
	kind = Kind.SPAWNER


## True when a vertical limit is set.
func has_roam_limit() -> bool:
	return roam_y_max > roam_y_min


## The limit in the space of a spawner whose origin sits at world y [param origin_y], as (low, high).
func local_roam_limit(origin_y: float) -> Vector2:
	return Vector2(roam_y_min - origin_y, roam_y_max - origin_y)


## [param y] (spawner space) held inside the limit; unchanged when none is set.
func clamp_local_y(y: float, origin_y: float) -> float:
	if not has_roam_limit():
		return y
	return clampf(y, roam_y_min - origin_y, roam_y_max - origin_y)
