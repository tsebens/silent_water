class_name SchoolSim
extends RefCounted
## Pure, deterministic school simulation: Couzin zones over the nearest
## neighbours, led by a noisy circle guide. No scene, no physics, no grid.
## `SchoolSim.step(state, tuning, dt)` advances everything; same seed and same
## steps always give the same state.

## Fixed simulation rate used by `advance`.
const STEP_HZ: float = 30.0

class State extends RefCounted:
	var positions: PackedVector3Array = PackedVector3Array()
	var velocities: PackedVector3Array = PackedVector3Array()
	## Per fish: preferred speed, repulsion radius.
	var pref_speed: PackedFloat32Array = PackedFloat32Array()
	var repulsion: PackedFloat32Array = PackedFloat32Array()
	## Per fish: phases of its three wander sines per axis (x, y, z each a Vector3).
	var wander_phase: Array[Vector3] = []
	var time: float = 0.0
	## Unwrapped angle of the guide around the circle centre (radians).
	var guide_angle: float = 0.0
	var guide_phase_radius: Vector3 = Vector3.ZERO
	var guide_phase_height: Vector3 = Vector3.ZERO
	var guide_phase_speed: Vector3 = Vector3.ZERO
	## True while the school as a whole is fleeing the sub.
	var fleeing: bool = false

	func count() -> int:
		return positions.size()


static func make_state(tuning: SchoolTuning) -> State:
	var s: State = State.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = tuning.seed_value
	s.guide_phase_radius = _rand_phase(rng)
	s.guide_phase_height = _rand_phase(rng)
	s.guide_phase_speed = _rand_phase(rng)
	var origin: Vector3 = guide_position(s, tuning)
	var heading: Vector3 = guide_tangent(s)
	for i: int in range(tuning.count):
		var offset: Vector3 = Vector3(
			rng.randf_range(-0.5, 0.5) * tuning.spawn_volume.x,
			rng.randf_range(-0.5, 0.5) * tuning.spawn_volume.y,
			rng.randf_range(-0.5, 0.5) * tuning.spawn_volume.z)
		var spread: float = tuning.speed_spread
		var pref: float = tuning.preferred_speed * (1.0 + rng.randf_range(-spread, spread))
		var jitter: Vector3 = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.25
		s.positions.append(origin + offset)
		s.velocities.append((heading + jitter).normalized() * pref)
		s.pref_speed.append(pref)
		s.repulsion.append(tuning.repulsion_radius * (1.0 + rng.randf_range(-tuning.spacing_spread, tuning.spacing_spread)))
		s.wander_phase.append(_rand_phase(rng))
	return s


static func _rand_phase(rng: RandomNumberGenerator) -> Vector3:
	return Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)


## Slow smooth noise in [-1, 1]: three incommensurate sines.
static func smooth_noise(phase: Vector3, t: float, rate: float) -> float:
	var w: float = TAU * rate * t
	return sin(w + phase.x) * 0.5 + sin(w * 1.618 + phase.y) * 0.3 + sin(w * 2.718 + phase.z) * 0.2


static func guide_radius(state: State, tuning: SchoolTuning) -> float:
	return tuning.circle_radius + tuning.radius_noise_amplitude * smooth_noise(state.guide_phase_radius, state.time, tuning.radius_noise_rate)


static func guide_height(state: State, tuning: SchoolTuning) -> float:
	return tuning.circle_height + tuning.height_noise_amplitude * smooth_noise(state.guide_phase_height, state.time, tuning.height_noise_rate)


static func guide_position(state: State, tuning: SchoolTuning) -> Vector3:
	var r: float = guide_radius(state, tuning)
	return tuning.circle_centre + Vector3(cos(state.guide_angle) * r, guide_height(state, tuning), sin(state.guide_angle) * r)


static func guide_tangent(state: State) -> Vector3:
	return Vector3(-sin(state.guide_angle), 0.0, cos(state.guide_angle))


static func centroid(state: State) -> Vector3:
	var c: Vector3 = Vector3.ZERO
	for p: Vector3 in state.positions:
		c += p
	return c / maxf(1.0, float(state.positions.size()))


## Index of the fish furthest ahead along the guide's direction of travel.
static func front_fish(state: State) -> int:
	var t: Vector3 = guide_tangent(state)
	var best: int = 0
	var best_d: float = -INF
	for i: int in range(state.positions.size()):
		var d: float = state.positions[i].dot(t)
		if d > best_d:
			best_d = d
			best = i
	return best


## Fixed-step accumulator: feed it each frame's delta. Returns
## `{steps: int, accum: float, alpha: float}`; run `steps` steps of 1/STEP_HZ,
## carry `accum` to the next call, and blend renders by `alpha` in [0, 1).
static func advance(accum: float, frame_dt: float) -> Dictionary:
	var total: float = accum + maxf(frame_dt, 0.0)
	var steps: int = int(floor(total * STEP_HZ + 1e-6))
	var rest: float = maxf(total - float(steps) / STEP_HZ, 0.0)
	return {"steps": steps, "accum": rest, "alpha": clampf(rest * STEP_HZ, 0.0, 0.999999)}


## `hull`, `sub_xf` and `sub_vel` describe the sub in the school's own space; with no hull, or no
## `tuning.avoidance`, the school ignores the sub and the step is unchanged.
static func step(state: State, tuning: SchoolTuning, dt: float, hull: SubObstacle = null,
		sub_xf: Transform3D = Transform3D.IDENTITY) -> void:
	var n: int = state.positions.size()
	# Guide first, so fish steer toward where it is now.
	var speed_scale: float = 1.0 + tuning.speed_noise_amplitude * smooth_noise(state.guide_phase_speed, state.time, tuning.speed_noise_rate)
	state.guide_angle += TAU / tuning.lap_time * speed_scale * dt
	state.time += dt
	var guide: Vector3 = guide_position(state, tuning)
	var away: Vector3 = Vector3.ZERO
	var speed_mult: float = 1.0
	var avoid: AvoidanceTuning = tuning.avoidance if hull != null else null
	if avoid != null:
		away = _update_flee(state, avoid, hull, sub_xf, guide)
		if state.fleeing:
			speed_mult = avoid.flee_speed_multiplier

	var new_vel: PackedVector3Array = state.velocities.duplicate()
	var cos_blind: float = cos(PI - deg_to_rad(tuning.blind_angle_deg) * 0.5)
	var smooth: float = 1.0 - exp(-dt / maxf(tuning.heading_smoothing, 0.0001))
	for i: int in range(n):
		var p: Vector3 = state.positions[i]
		var v: Vector3 = state.velocities[i]
		var fwd: Vector3 = v.normalized() if v.length_squared() > 0.000001 else guide_tangent(state)

		var seen: Array[Vector2] = []
		for j: int in range(n):
			if j == i:
				continue
			var d: Vector3 = state.positions[j] - p
			var d2: float = d.length_squared()
			if d2 > 0.000001 and d.normalized().dot(fwd) < cos_blind:
				continue # in the blind volume
			seen.append(Vector2(d2, float(j)))
		seen.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x or (a.x == b.x and a.y < b.y))
		if seen.size() > tuning.neighbour_count:
			seen.resize(tuning.neighbour_count)

		var rep_r: float = state.repulsion[i]
		var rep: Vector3 = Vector3.ZERO
		var ori: Vector3 = Vector3.ZERO
		var att: Vector3 = Vector3.ZERO
		var n_rep: int = 0
		var n_ori: int = 0
		var n_att: int = 0
		for e: Vector2 in seen:
			var j: int = int(e.y)
			var dist: float = sqrt(e.x)
			var dir: Vector3 = (state.positions[j] - p) / maxf(dist, 0.0001)
			if dist < rep_r:
				rep -= dir
				n_rep += 1
			elif dist < tuning.orientation_radius:
				var vj: Vector3 = state.velocities[j]
				if vj.length_squared() > 0.000001:
					ori += vj.normalized()
					n_ori += 1
			elif dist < tuning.attraction_radius:
				att += dir
				n_att += 1

		var heading: Vector3 = Vector3.ZERO
		if n_rep > 0:
			heading = rep.normalized() * tuning.repulsion_weight
		else:
			var parts: int = 0
			if n_ori > 0:
				heading += ori.normalized() * tuning.orientation_weight
				parts += 1
			if n_att > 0:
				heading += att.normalized() * tuning.attraction_weight
				parts += 1
			if parts > 1:
				heading /= float(parts)
			# Guide pull and wander yield to repulsion; otherwise they add in.
			var to_guide: Vector3 = guide - p
			var gd: float = to_guide.length()
			if gd > 0.0001 and not state.fleeing:
				heading += to_guide / gd * tuning.guide_weight * clampf(gd / tuning.attraction_radius, 0.0, 1.0)
			var ph: Vector3 = state.wander_phase[i]
			heading += Vector3(
				smooth_noise(Vector3(ph.x, ph.y, ph.z), state.time, tuning.wander_rate),
				smooth_noise(Vector3(ph.y, ph.z, ph.x), state.time, tuning.wander_rate) * 0.5,
				smooth_noise(Vector3(ph.z, ph.x, ph.y), state.time, tuning.wander_rate)) * tuning.wander_strength
			# Keep cruising when nothing pulls on the fish.
			heading += fwd * 0.5
		if state.fleeing:
			heading += away * tuning.flee_weight
		var desired: Vector3 = v
		if heading.length_squared() > 0.000001:
			desired = heading.normalized() * state.pref_speed[i] * speed_mult
		var eased: Vector3 = v.lerp(desired, smooth)
		var dv: Vector3 = (eased - v).limit_length(tuning.max_force * speed_mult * dt)
		var nv: Vector3 = v + dv
		var speed: float = nv.length()
		if speed > tuning.max_speed * speed_mult:
			nv = nv / speed * tuning.max_speed * speed_mult
		elif speed < tuning.min_speed:
			nv = (nv / speed if speed > 0.0001 else fwd) * tuning.min_speed
		new_vel[i] = nv

	state.velocities = new_vel
	for i: int in range(n):
		state.positions[i] += new_vel[i] * dt
		if tuning.limit_y:
			var p: Vector3 = state.positions[i]
			var cy: float = clampf(p.y, tuning.limit_min_y, tuning.limit_max_y)
			if cy != p.y:
				p.y = cy
				state.positions[i] = p
				var v: Vector3 = state.velocities[i]
				v.y = 0.0
				state.velocities[i] = v
	if avoid != null:
		_push_out_of_hull(state, avoid, hull, sub_xf)


## Tests the school's centroid and guide against the sub and updates `state.fleeing`.
## Returns the unit direction away from the hull, from the centroid.
static func _update_flee(state: State, avoid: AvoidanceTuning, hull: SubObstacle, sub_xf: Transform3D, guide: Vector3) -> Vector3:
	var c: Vector3 = centroid(state)
	var near_c: Vector3 = hull.axis_point(sub_xf, c)
	var near_g: Vector3 = hull.axis_point(sub_xf, guide)
	var gap_c: float = c.distance_to(near_c) - hull.hull_radius
	var gap_g: float = guide.distance_to(near_g) - hull.hull_radius
	state.fleeing = minf(gap_c, gap_g) < avoid.trigger_radius
	var d: Vector3 = c - near_c
	if d.length_squared() < 1e-8:
		return sub_xf.basis.y
	return d.normalized()


## Moves every fish that is inside the padded hull to the nearest point outside it.
static func _push_out_of_hull(state: State, avoid: AvoidanceTuning, hull: SubObstacle, sub_xf: Transform3D) -> void:
	var reach: float = hull.bounding_radius() + avoid.body_radius
	for i: int in range(state.positions.size()):
		var p: Vector3 = state.positions[i]
		if p.distance_to(sub_xf.origin) <= reach:
			state.positions[i] = hull.push_out(sub_xf, p, avoid.body_radius)
