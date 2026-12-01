class_name DiverMotion
extends RefCounted
## Pure model of a diver in a suit: walks the seabed with momentum, and hops
## with pneumatic bursts that spend the suit's air. No nodes; the caller feeds
## input and the ground, and reads position and velocity back.

var tuning: DiverMotionTuning
var suit: DiveSuitModel
var position: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
## Which way the body faces, radians about Y (0 faces -Z).
var yaw: float = 0.0
var cooldown_left: float = 0.0
var grounded: bool = true


func _init(t: DiverMotionTuning = null, s: DiveSuitModel = null) -> void:
	tuning = t if t != null else DiverMotionTuning.new()
	suit = s if s != null else DiveSuitModel.new()


func facing() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


## Turn the body toward [param target_yaw] by at most the body turn rate.
func turn_body(target_yaw: float, dt: float) -> void:
	yaw += clampf(angle_difference(yaw, target_yaw), -tuning.body_turn_rate * dt, tuning.body_turn_rate * dt)


## Speed factor for walking along [param dir] on ground with [param normal]:
## downhill is faster, uphill slower (Player's rule).
func slope_factor(dir: Vector3, normal: Vector3) -> float:
	var flat_dir: Vector3 = Vector3(dir.x, 0.0, dir.z)
	var downhill_dir: Vector3 = Vector3(normal.x, 0.0, normal.z)
	if flat_dir.length_squared() == 0.0 or downhill_dir.length_squared() == 0.0:
		return 1.0
	var tilt: float = acos(clampf(normal.normalized().y, -1.0, 1.0))
	var downhill: float = flat_dir.normalized().dot(downhill_dir.normalized())
	return clampf(1.0 + downhill * sin(tilt) * tuning.slope_speed_effect, 0.35, 1.4)


## Step by [param dt]. [param input] is x right, y back (like Player), in the
## body's frame. [param ground_normal] and [param ground_y] describe the seabed
## under the diver.
func step(dt: float, input: Vector2, ground_normal: Vector3 = Vector3.UP, ground_y: float = 0.0) -> void:
	cooldown_left = maxf(cooldown_left - dt, 0.0)
	var wish_dir: Vector3 = Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)
	if wish_dir.length_squared() > 1.0:
		wish_dir = wish_dir.normalized()
	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	if grounded:
		var wish: Vector3 = wish_dir * tuning.walk_speed * slope_factor(wish_dir, ground_normal)
		var rate: float = tuning.acceleration if wish_dir.length_squared() > 0.0 else tuning.deceleration
		horizontal = horizontal.move_toward(wish, rate * dt)
		if horizontal.length() > tuning.walk_speed:
			horizontal = horizontal.limit_length(tuning.walk_speed)
		velocity.y = 0.0
	else:
		horizontal = horizontal.move_toward(Vector3.ZERO, tuning.burst_decay * 0.25 * dt)
		velocity.y = move_toward(velocity.y, -tuning.sink_rate, tuning.burst_decay * dt)
	velocity = Vector3(horizontal.x, velocity.y, horizontal.z)
	position += velocity * dt
	var ceiling: float = ground_y + tuning.rise_cap
	if position.y >= ceiling:
		position.y = ceiling
		velocity.y = minf(velocity.y, 0.0)
	if position.y <= ground_y:
		position.y = ground_y
		velocity.y = 0.0
		grounded = true
	else:
		grounded = false


## Whether a step of [param rise] metres is walked up.
func can_step_up(rise: float) -> bool:
	return rise <= tuning.step_up_height


## Walk up a step of [param rise] if it is low enough. True if taken.
func step_up(rise: float) -> bool:
	if not can_step_up(rise):
		return false
	position.y += rise
	return true


func can_burst(cost: float) -> bool:
	return cooldown_left <= 0.0 and suit.air >= cost


## An upward burst. False (and nothing spent) on cooldown or short of air.
func burst_up() -> bool:
	if not can_burst(tuning.burst_up_air_cost) or not suit.spend_air(tuning.burst_up_air_cost):
		return false
	velocity.y = tuning.burst_up_impulse
	grounded = false
	cooldown_left = tuning.burst_cooldown
	return true


## A burst along the facing. False (and nothing spent) on cooldown or short of air.
func burst_forward() -> bool:
	if not can_burst(tuning.burst_forward_air_cost) or not suit.spend_air(tuning.burst_forward_air_cost):
		return false
	var f: Vector3 = facing() * tuning.burst_forward_impulse
	velocity.x += f.x
	velocity.z += f.z
	cooldown_left = tuning.burst_cooldown
	return true
