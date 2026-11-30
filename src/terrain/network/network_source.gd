class_name NetworkSource
extends Resource
## A power source feeding the network: an external trunk or a site's plant.

@export var id: int = 0
## Source type id (a site type's plant, or &"external").
@export var kind: StringName = &"external"
## World position (m).
@export var position: Vector3 = Vector3.ZERO
## The junction it feeds.
@export var junction_id: int = -1
## Amperage it supplies.
@export var strength: float = 0.0


## Canonical text of every field, for the record digest.
func canonical() -> String:
	return "S|%d|%s|%s|%d|%s" % [id, kind, var_to_str(position), junction_id, var_to_str(strength)]
