class_name SpawnerDef
extends DecorationDef
## A [DecorationDef] whose entry places a spawner node instead of drawn props. The spawner owns its creatures:
## how many, where they start and how far they roam from the placement point.

## Most creatures one spawner places.
@export var creature_count: int = 12
## Radius (m) around the placement point that the creatures stay inside.
@export var roam_radius: float = 20.0


func _init() -> void:
	kind = Kind.SPAWNER
