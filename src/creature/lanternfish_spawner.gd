class_name LanternfishSpawner
extends SchoolSpawner
## A spawner for a shoal of lanternfish: a [School] built from the lanternfish tuning, sized and bounded by the
## def's count and roam radius. Seeded, so every peer builds the same shoal.

const TUNING: SchoolTuning = preload("res://src/creature/lanternfish_school_tuning.tres")


## Builds the shoal for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int, base: SchoolTuning = null) -> void:
	super.setup(def, seed_value, base if base != null else TUNING)
