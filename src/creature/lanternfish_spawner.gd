class_name LanternfishSpawner
extends SchoolSpawner
## A spawner for a shoal of lanternfish: a [School] built from the lanternfish tuning, sized and bounded by the
## def's count and roam radius. Seeded, so every peer builds the same shoal.

const TUNING: SchoolTuning = preload("res://src/creature/lanternfish_school_tuning.tres")

## How the shoal's fish react to the sub. Flee by default; switch the tuning per spawner.
@export var avoidance: AvoidanceTuning = preload("res://src/creature/avoidance_flee_tuning.tres")

var _avoid: SpawnerAvoidance = SpawnerAvoidance.new(null, 0)

## Runs after the school has presented its fish this frame, so the displacement is applied on top of it.
func _init() -> void:
	process_priority = 100


## Builds the shoal for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int, base: SchoolTuning = null) -> void:
	super.setup(def, seed_value, base if base != null else TUNING)
	_avoid = SpawnerAvoidance.new(avoidance, creature_count())


## Displaces each fish away from the sub, after the school has placed it. Call after the school's own step.
func step_avoidance(delta: float) -> void:
	var hull: SubObstacle = _avoid.hull_for(self)
	if hull == null or school == null:
		return
	for i: int in range(school.fish.size()):
		var f: HerringSwimmer = school.fish[i]
		var r: Dictionary = _avoid.apply(i, school.transform * f.position, self, hull, delta)
		f.position = school.transform.affine_inverse() * (r["position"] as Vector3)


func _process(delta: float) -> void:
	step_avoidance(delta)
