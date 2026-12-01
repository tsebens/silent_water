class_name SpawnerAvoidance
extends RefCounted
## Per-creature [AvoidanceModel]s for one spawner. The spawner keeps computing each creature's natural position in its
## own space; this displaces it away from the sub and reports the animation speed multiplier. With no sub in the
## scene, or no tuning, the natural position comes back unchanged.

var tuning: AvoidanceTuning
var _models: Array[AvoidanceModel] = []


func _init(t: AvoidanceTuning, count: int) -> void:
	tuning = t
	if t == null:
		return
	for i: int in range(maxi(count, 0)):
		_models.append(AvoidanceModel.new(t))


## The sub as the spawner sees it, or null when there is none to avoid.
func hull_for(spawner: Node3D) -> SubObstacle:
	if tuning == null or spawner == null or not spawner.is_inside_tree():
		return null
	return SubObstacle.find(spawner.get_tree())


## Returns {"position": Vector3 (spawner space), "speed": float} for creature [param i] at spawner-space [param natural].
func apply(i: int, natural: Vector3, spawner: Node3D, hull: SubObstacle, dt: float) -> Dictionary:
	if hull == null or i >= _models.size():
		return {"position": natural, "speed": 1.0}
	var gt: Transform3D = spawner.global_transform
	var r: Dictionary = _models[i].step(gt * natural, hull.sub_transform(), hull.sub_velocity(), dt, hull)
	return {"position": gt.affine_inverse() * (r["position"] as Vector3), "speed": r["speed"] as float}
