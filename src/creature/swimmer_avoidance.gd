class_name SwimmerAvoidance
extends RefCounted
## Shared by the open-water spawners: runs one [AvoidanceModel] per creature and converts between the
## spawner's local space and the sub's world space. With no sub in the scene it returns the natural
## position untouched, so spawners behave exactly as they did before avoidance.

var tuning: AvoidanceTuning
## Set by tests; otherwise found lazily through the `sub_frame` group.
var obstacle: SubObstacle = null

var _models: Array[AvoidanceModel] = []
var _prev_offset: Array[Vector3] = []


func _init(t: AvoidanceTuning = null) -> void:
	tuning = t


func reset() -> void:
	_models.clear()
	_prev_offset.clear()


## Returns {"position": Vector3 (spawner-local), "speed": float, "velocity": Vector3 (extra local m/s from the
## displacement)}. `natural` is in the spawner's local space.
func displace(spawner: Node3D, i: int, natural: Vector3, dt: float) -> Dictionary:
	var out: Dictionary = {"position": natural, "speed": 1.0, "velocity": Vector3.ZERO}
	if tuning == null or not spawner.is_inside_tree():
		return out
	if obstacle == null:
		obstacle = SubObstacle.find(spawner.get_tree())
	if obstacle == null:
		return out
	while _models.size() <= i:
		_models.append(AvoidanceModel.new(tuning))
		_prev_offset.append(Vector3.ZERO)
	var root: Node3D = obstacle.world_root()
	var to_world: Transform3D = spawner.global_transform
	if root != null:
		to_world = root.global_transform.affine_inverse() * to_world
	var r: Dictionary = _models[i].step(to_world * natural, obstacle.sub_transform(), obstacle.sub_velocity(), dt, obstacle)
	out["speed"] = r["speed"]
	var world_pos: Vector3 = r["position"] as Vector3
	var model: AvoidanceModel = _models[i]
	if model.offset == Vector3.ZERO:
		# Fully relaxed: return the exact natural position, free of conversion round-off.
		_prev_offset[i] = Vector3.ZERO
		return out
	var local_pos: Vector3 = to_world.affine_inverse() * world_pos
	out["position"] = local_pos
	var off: Vector3 = local_pos - natural
	if dt > 0.0:
		out["velocity"] = (off - _prev_offset[i]) / dt
	_prev_offset[i] = off
	return out
