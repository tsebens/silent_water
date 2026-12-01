class_name School
extends Node3D
## Presents a [SchoolSim]: one fish scene per agent, simulated locally at the fixed 30 Hz
## step and interpolated for rendering. Unreplicated: each peer runs it from the same seed.
## Changing `count` or assigning a new `tuning` re-spawns.

@export var tuning: SchoolTuning = preload("res://src/creature/herring_school_tuning.tres"):
	set(v):
		tuning = v
		if is_inside_tree():
			respawn()
## Number of fish; 0 or less uses `tuning.count`. Setting it re-spawns.
@export var count: int = 0:
	set(v):
		count = v
		if is_inside_tree():
			respawn()

var state: SchoolSim.State = null
var fish: Array[HerringSwimmer] = []
var _prev_pos: PackedVector3Array = PackedVector3Array()
var _headings: PackedVector3Array = PackedVector3Array()
var _prev_headings: PackedVector3Array = PackedVector3Array()
var _banks: PackedFloat32Array = PackedFloat32Array()
var _prev_banks: PackedFloat32Array = PackedFloat32Array()
var _prev_vel: PackedVector3Array = PackedVector3Array()
var _accum: float = 0.0
var _sim_tuning: SchoolTuning = null


func _ready() -> void:
	respawn()


func fish_count() -> int:
	return count if count > 0 else tuning.count


## Free any fish and rebuild the sim and the fish from `tuning.seed_value`.
func respawn() -> void:
	for f: HerringSwimmer in fish:
		remove_child(f)
		f.free()
	fish.clear()
	if tuning == null:
		state = null
		return
	var t: SchoolTuning = tuning
	if count > 0 and count != t.count:
		t = t.duplicate() as SchoolTuning
		t.count = count
	state = SchoolSim.make_state(t)
	_accum = 0.0
	_prev_pos = state.positions.duplicate()
	_prev_vel = state.velocities.duplicate()
	_headings = PackedVector3Array()
	_banks = PackedFloat32Array()
	for v: Vector3 in state.velocities:
		_headings.append(v.normalized())
		_banks.append(0.0)
	_prev_headings = _headings.duplicate()
	_prev_banks = _banks.duplicate()
	_sim_tuning = t
	for i: int in range(state.count()):
		var f: HerringSwimmer = null
		if t.fish_scene != null:
			f = t.fish_scene.instantiate() as HerringSwimmer
		if f == null:
			push_error("School: fish_scene is not a HerringSwimmer")
			return
		add_child(f)
		fish.append(f)
	_present(1.0)


func _process(delta: float) -> void:
	if state == null:
		return
	var adv: Dictionary = SchoolSim.advance(_accum, delta)
	_accum = adv["accum"] as float
	for k: int in range(adv["steps"] as int):
		step_once()
	_present(adv["alpha"] as float)


## One fixed step of the sim plus the per-fish presentation state.
func step_once() -> void:
	var dt: float = 1.0 / SchoolSim.STEP_HZ
	_prev_pos = state.positions.duplicate()
	_prev_vel = state.velocities.duplicate()
	_prev_headings = _headings.duplicate()
	_prev_banks = _banks.duplicate()
	var hull: SubObstacle = SubObstacle.find(get_tree()) if _sim_tuning.avoidance != null and is_inside_tree() else null
	var sub_xf: Transform3D = Transform3D.IDENTITY
	if hull != null:
		sub_xf = global_transform.affine_inverse() * hull.sub_transform()
	SchoolSim.step(state, _sim_tuning, dt, hull, sub_xf)
	for i: int in range(state.count()):
		var sw: SwimTuning = fish[i].tuning if i < fish.size() else null
		var r: Dictionary = fish_motion(sw, _sim_tuning, _headings[i], _banks[i], _prev_vel[i], state.velocities[i], dt)
		_headings[i] = r["heading"] as Vector3
		_banks[i] = r["bank"] as float
		if i < fish.size():
			var f: HerringSwimmer = fish[i]
			var speed: float = state.velocities[i].length()
			f.set_speed_mps(speed, _sim_tuning.stride_length)
			f.set_speed(inverse_lerp(_sim_tuning.min_speed, _sim_tuning.max_speed, speed))
			f.set_turn(r["turn"] as float)


## Pure per-fish kinematics for one step. Moves `heading` toward the velocity's direction
## by at most the turn-rate cap, and returns
## `{heading, turn, bank, yaw_rate}`: `turn` in -1..1 (positive = left, a positive yaw
## about +Y), `bank` in radians (positive rolls into a left turn), capped at the school's limit.
static func fish_motion(swim: SwimTuning, school: SchoolTuning, heading: Vector3,
		bank: float, old_vel: Vector3, new_vel: Vector3, dt: float) -> Dictionary:
	if swim == null:
		swim = SwimTuning.new()
	var new_heading: Vector3 = heading
	if new_vel.length_squared() > 0.000001:
		var want: Vector3 = new_vel.normalized()
		var ang: float = heading.angle_to(want)
		var cap: float = deg_to_rad(swim.max_turn_rate_deg) * dt
		if ang > 0.000001:
			var axis: Vector3 = heading.cross(want)
			if axis.length_squared() < 0.0000001:
				axis = Vector3.UP.cross(heading)
				if axis.length_squared() < 0.0000001:
					axis = Vector3.RIGHT
			new_heading = heading.rotated(axis.normalized(), minf(ang, cap)).normalized()
	# Rate about +Y of the horizontal projection, robust to a pitching heading.
	var yaw_rate: float = 0.0
	var h0: Vector3 = Vector3(heading.x, 0.0, heading.z)
	var h1: Vector3 = Vector3(new_heading.x, 0.0, new_heading.z)
	if h0.length_squared() > 0.000001 and h1.length_squared() > 0.000001:
		yaw_rate = h0.signed_angle_to(h1, Vector3.UP) / dt
	var turn: float = clampf(yaw_rate / deg_to_rad(swim.full_turn_rate_deg), -1.0, 1.0)
	# Lateral acceleration, positive to the fish's left (+Y x heading).
	var accel: Vector3 = (new_vel - old_vel) / dt
	var side: Vector3 = Vector3.UP.cross(new_heading)
	var lateral: float = accel.dot(side.normalized()) if side.length_squared() > 0.000001 else 0.0
	var limit: float = deg_to_rad(school.bank_limit_deg)
	var new_bank: float = clampf(deg_to_rad(swim.bank_deg_per_accel) * lateral, -limit, limit)
	return {"heading": new_heading, "turn": turn, "bank": new_bank, "yaw_rate": yaw_rate}


func _present(alpha: float) -> void:
	for i: int in range(mini(fish.size(), state.count())):
		var f: HerringSwimmer = fish[i]
		var h: Vector3 = _prev_headings[i].lerp(_headings[i], alpha)
		if h.length_squared() < 0.000001:
			h = _headings[i]
		h = h.normalized()
		var bank: float = lerpf(_prev_banks[i], _banks[i], alpha)
		var up: Vector3 = Vector3.UP if absf(h.y) < 0.999 else Vector3.RIGHT
		var basis: Basis = _basis_for(h, up, bank)
		f.transform = Transform3D(basis, _prev_pos[i].lerp(state.positions[i], alpha))


## Model nose is +Z: the basis's Z axis is the heading; X is the fish's left; roll about Z.
static func _basis_for(h: Vector3, up: Vector3, bank: float) -> Basis:
	var x: Vector3 = up.cross(h).normalized()
	var y: Vector3 = h.cross(x)
	var b: Basis = Basis(x, y, h)
	return Basis(h, -bank) * b
