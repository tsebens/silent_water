class_name CrawlerAvoidance
extends RefCounted
## What a floor crawler's spawner does about the sub (#1952): push creatures out of the hull, and for the octopus a
## short flee. Reads the sub through [SubObstacle]; with no sub in the scene every call returns its input unchanged.

const FLEE_TUNING: AvoidanceTuning = preload("res://src/creature/crawler_flee_tuning.tres")
const PUSH_OUT_TUNING: AvoidanceTuning = preload("res://src/creature/crawler_push_out_tuning.tres")

## Settable by tests; otherwise found from the tree on first use.
var obstacle: SubObstacle = null
var _models: Array[AvoidanceModel] = []
var _tuning: AvoidanceTuning


func _init(flee: bool) -> void:
	_tuning = FLEE_TUNING if flee else PUSH_OUT_TUNING


## The obstacle in use, or null when there is no sub.
func get_obstacle(tree: SceneTree) -> SubObstacle:
	if obstacle == null:
		obstacle = SubObstacle.find(tree)
	return obstacle


## Drops the per-creature state; call from the spawner's setup.
func reset() -> void:
	_models.clear()


## Moves creature [param i] (natural world position [param natural]) out of the hull and away from the sub.
## Returns {"position": Vector3, "speed": float} in world space.
func step(tree: SceneTree, i: int, natural: Vector3, dt: float) -> Dictionary:
	var o: SubObstacle = get_obstacle(tree)
	if o == null:
		return {"position": natural, "speed": 1.0}
	while _models.size() <= i:
		_models.append(AvoidanceModel.new(_tuning))
	return _models[i].step(natural, o.sub_transform(), o.sub_velocity(), dt, o)


## Hull push-out only, for creatures that move themselves: [param world] moved outside the padded hull.
func push_out(tree: SceneTree, world: Vector3) -> Vector3:
	var o: SubObstacle = get_obstacle(tree)
	if o == null:
		return world
	return o.push_out(o.sub_transform(), world, _tuning.body_radius)
