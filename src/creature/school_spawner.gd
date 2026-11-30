class_name SchoolSpawner
extends Node3D
## A spawner for [School]: owns one school of at most `creature_count` fish that roams within `roam_radius` of
## this node. Freed with its parent tile, which frees the school and its fish. Unreplicated: every peer builds
## the same school from the same seed. `School` itself is not changed; the spawner only shapes its tuning.

## Fraction of the roam radius used by each part of the school's path.
const CIRCLE_FRACTION: float = 0.45
const NOISE_FRACTION: float = 0.1
const SPAWN_FRACTION: float = 0.3

var school: School = null


## Builds the school for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int, base: SchoolTuning = null) -> void:
	if school != null:
		school.free()
	var t: SchoolTuning = (base if base != null else preload("res://src/creature/herring_school_tuning.tres")).duplicate() as SchoolTuning
	var r: float = maxf(def.roam_radius, 1.0)
	t.count = maxi(def.creature_count, 0)
	t.seed_value = seed_value
	t.circle_centre = Vector3.ZERO
	t.circle_radius = r * CIRCLE_FRACTION
	t.radius_noise_amplitude = r * NOISE_FRACTION
	t.height_noise_amplitude = minf(t.height_noise_amplitude, r * NOISE_FRACTION)
	t.spawn_volume = Vector3(r * SPAWN_FRACTION, minf(t.spawn_volume.y, r * SPAWN_FRACTION), r * SPAWN_FRACTION)
	school = School.new()
	school.name = "School"
	school.tuning = t
	add_child(school)


## How many creatures this spawner owns (declared, so it is known before the node enters the tree).
func creature_count() -> int:
	return school.fish_count() if school != null else 0
