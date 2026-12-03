class_name SurvivorFollow
extends RefCounted
## Pure follow step: where a survivor stands after [method step] given its leader.
## Straight-line pathing on the floor plane; the vertical axis is left alone.

var tuning: SurvivorTuning


func _init(t: SurvivorTuning) -> void:
	tuning = t


## True when the leader is further away than the survivor may follow.
func beyond_lead(pos: Vector3, leader: Vector3) -> bool:
	return _flat(leader - pos).length() > tuning.lead_limit


## New position after [param delta] seconds of following. Holds at the stop
## distance, and does not move at all while the leader is beyond the lead limit.
func step(pos: Vector3, leader: Vector3, delta: float) -> Vector3:
	var to: Vector3 = _flat(leader - pos)
	var d: float = to.length()
	if d > tuning.lead_limit or d <= tuning.stop_distance:
		return pos
	var travel: float = minf(tuning.follow_speed * delta, d - tuning.stop_distance)
	return pos + to / d * travel


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)
