class_name AvoidanceModel
extends RefCounted
## One creature's reaction to the sub. A pure stateful step: the same inputs in the same order
## give the same outputs. The creature's own swim behaviour supplies the natural position;
## this returns where it is displaced to and the speed multiplier to apply.

enum State { IDLE, APPROACH, HOLD, LEAVE, FLEE, COOLDOWN }

var tuning: AvoidanceTuning
var state: State = State.IDLE
var offset: Vector3 = Vector3.ZERO

var _hold_left: float = 0.0


func _init(t: AvoidanceTuning) -> void:
	tuning = t


## Returns {"position": Vector3, "speed": float}. `sub_xf`/`sub_vel` are the sub's world pose and velocity.
## `hull` may be null (no sub hull to push out of).
func step(natural: Vector3, sub_xf: Transform3D, sub_vel: Vector3, dt: float, hull: SubObstacle) -> Dictionary:
	var reach: float = tuning.trigger_radius + (hull.bounding_radius() if hull != null else 0.0)
	var pos: Vector3 = natural + offset
	# Early out: one distance check, no hull work, when the sub is far from both spots.
	if offset == Vector3.ZERO and natural.distance_to(sub_xf.origin) > reach:
		state = State.IDLE
		return {"position": natural, "speed": 1.0}
	var padding: float = tuning.body_radius
	var axis: Vector3 = _axis(hull, sub_xf, pos)
	var hull_r: float = (hull.hull_radius if hull != null else 0.0) + padding
	var gap: float = maxf(pos.distance_to(axis) - hull_r, 0.0)
	var away: Vector3 = _away(pos, axis, sub_xf)
	var speed: float = 1.0

	var natural_gap: float = maxf(natural.distance_to(_axis(hull, sub_xf, natural)) - hull_r, 0.0)
	var closing: float = maxf(sub_vel.dot(away), 0.0)
	if tuning.mode == AvoidanceTuning.Mode.FLEE:
		if gap < tuning.trigger_radius:
			state = State.FLEE
		elif state == State.FLEE:
			state = State.COOLDOWN
	else:
		match state:
			State.IDLE:
				if gap < tuning.trigger_radius:
					state = State.APPROACH
			State.APPROACH, State.HOLD:
				if closing > tuning.give_up_closing_speed:
					state = State.FLEE
			State.LEAVE:
				if closing > tuning.give_up_closing_speed:
					state = State.FLEE
			State.FLEE:
				if gap >= tuning.trigger_radius:
					state = State.COOLDOWN
		if state == State.APPROACH and gap <= tuning.curious_standoff:
			state = State.HOLD
			_hold_left = tuning.hold_time
	if state == State.COOLDOWN and natural_gap >= tuning.trigger_radius:
		state = State.IDLE

	match state:
		State.FLEE:
			speed = tuning.flee_speed_multiplier
			if gap < tuning.trigger_radius:
				offset += away * tuning.flee_push_speed * dt
			else:
				state = State.COOLDOWN
		State.LEAVE:
			if gap < tuning.trigger_radius:
				offset += away * tuning.flee_push_speed * dt
			else:
				state = State.COOLDOWN
		State.APPROACH:
			var move: float = minf(tuning.curious_approach_speed * dt, gap - tuning.curious_standoff)
			offset -= away * maxf(move, 0.0)
		State.HOLD:
			_hold_left -= dt
			if _hold_left <= 0.0:
				state = State.LEAVE
		_:
			_recover(natural, sub_xf, hull, hull_r, dt)

	pos = natural + offset
	if hull != null and pos.distance_to(sub_xf.origin) <= hull.bounding_radius() + padding:
		pos = hull.push_out(sub_xf, pos, padding)
		offset = pos - natural
	if state == State.IDLE and offset.length_squared() < 1e-8:
		offset = Vector3.ZERO
	return {"position": pos, "speed": speed}


## Relaxes the offset toward zero, but never back into the trigger radius.
func _recover(natural: Vector3, sub_xf: Transform3D, hull: SubObstacle, hull_r: float, dt: float) -> void:
	var len: float = offset.length()
	if len == 0.0:
		return
	var shrunk: Vector3 = offset * (maxf(len - tuning.recover_rate * dt, 0.0) / len)
	var gap: float = (natural + shrunk).distance_to(_axis(hull, sub_xf, natural + shrunk)) - hull_r
	if gap >= tuning.trigger_radius:
		offset = shrunk


func _axis(hull: SubObstacle, sub_xf: Transform3D, p: Vector3) -> Vector3:
	return hull.axis_point(sub_xf, p) if hull != null else sub_xf.origin


func _away(pos: Vector3, axis: Vector3, sub_xf: Transform3D) -> Vector3:
	var d: Vector3 = pos - axis
	if d.length_squared() < 1e-8:
		return sub_xf.basis.y
	return d.normalized()
