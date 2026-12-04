extends TestCase

const DT: float = 1.0 / 60.0

var m: SubPhysicsModel


func before_each() -> void:
	m = SubPhysicsModel.new()
	m.position = Vector3(0, -50, 0)


func _run(seconds: float, order: float = 0.0, rudder: float = 0.0, planes: float = 0.0, flood: float = 0.0, blow: float = 0.0) -> void:
	for i: int in range(int(seconds / DT)):
		m.step(DT, order, rudder, planes, flood, blow)


func test_neutral_near_half_tank() -> void:
	m.tank_water_t = m.tank_capacity_t * 0.5
	expect(absf(m.buoyancy_accel()) < 0.01, "buoyancy at half tank %f" % m.buoyancy_accel())


func test_full_tank_sinks_empty_tank_rises() -> void:
	m.tank_water_t = m.tank_capacity_t
	_run(30.0)
	expect(m.velocity.y < -1.5, "full tank sink rate %f" % m.velocity.y)
	expect(m.velocity.y > -2.6, "sink rate should be capped by drag, got %f" % m.velocity.y)
	before_each()
	m.tank_water_t = 0.0
	m.position = Vector3(0, -250, 0)
	_run(30.0)
	expect(m.velocity.y > 1.5, "empty tank rise rate %f" % m.velocity.y)


func test_straight_drop_reaches_250m_in_about_two_minutes() -> void:
	m.position = Vector3.ZERO
	m.tank_water_t = m.tank_capacity_t
	var t: float = 0.0
	while t < 240.0 and m.position.y > -250.0:
		m.step(DT, 0.0, 0.0, 0.0, 0.0, 0.0)
		t += DT
	print("[drop] reached 250 m after %.1f s, vy %.2f" % [t, m.velocity.y])
	expect(t > 105.0 and t < 150.0, "full tank passes 250 m in about two minutes (%f s)" % t)
	expect_near(m.angles.x, 0.0, 0.01, "no nose-over on a straight drop")
	expect_near(m.forward_speed(), 0.0, 0.05, "no forward speed gained")


func test_full_blow_from_250m_surfaces_in_comparable_time() -> void:
	m.position = Vector3(0, -250, 0)
	m.tank_water_t = m.tank_capacity_t
	var t: float = 0.0
	while t < 240.0 and not m.is_surfaced():
		m.step(DT, 0.0, 0.0, 0.0, 0.0, 1.0)
		t += DT
	print("[rise] surfaced after %.1f s" % t)
	expect(t > 90.0 and t < 160.0, "full blow from 250 m surfaces in about two minutes (%f s)" % t)
	_run(30.0, 0.0, 0.0, 0.0, 0.0, 1.0)
	expect(m.position.y <= 0.0, "never flies out of the water (y=%f)" % m.position.y)
	expect(m.position.y > -3.0, "settles riding at the surface (y=%f)" % m.position.y)
	expect(absf(m.velocity.y) < 0.2, "surface damping settles the bob (vy=%f)" % m.velocity.y)


func test_heavier_payload_slows_climb() -> void:
	m.tank_water_t = 0.0
	m.position = Vector3(0, -250, 0)
	_run(30.0)
	var light: float = m.velocity.y
	before_each()
	m.tank_water_t = 0.0
	m.position = Vector3(0, -250, 0)
	m.payload_t += 5.0
	_run(30.0)
	expect(m.velocity.y < light - 0.1, "salvage weight should slow the climb (%f vs %f)" % [m.velocity.y, light])


func test_full_ahead_top_speed_about_6_75() -> void:
	_run(120.0, 1.0)
	expect_near(m.forward_speed(), 6.75, 0.3, "top speed")


## The old model's constants, to compare handling against (#1881).
func _old_model() -> SubPhysicsModel:
	var o: SubPhysicsModel = SubPhysicsModel.new()
	o.thrust_accel = 0.45
	o.drag.z = 0.0222
	o.rudder_authority = 0.04
	o.planes_authority = 0.02
	o.heel_factor = 0.05
	return o


func test_steady_speed_at_ordered_output_is_6_75_root_e() -> void:
	for e: float in [0.25, 0.5, 0.8, 1.0]:
		var t: SubPhysicsModel = SubPhysicsModel.new()
		t.position = Vector3(0, -50, 0)
		t.tank_water_t = t.displacement_t - t.dry_mass_t - t.payload_t
		for i: int in range(int(240.0 / DT)):
			t.velocity.y = 0.0
			t.step(DT, e, 0, 0, 0, 0)
			t.position.y = -50.0
		expect_near(t.forward_speed(), 6.75 * sqrt(e), 0.05, "steady speed at e=%f" % e)


func _time_to_fraction(t: SubPhysicsModel, fraction: float) -> float:
	t.position = Vector3(0, -50, 0)
	t.tank_water_t = t.displacement_t - t.dry_mass_t - t.payload_t
	var target: float = t.top_forward_speed() * fraction
	var elapsed: float = 0.0
	while t.forward_speed() < target and elapsed < 300.0:
		t.velocity.y = 0.0
		t.step(DT, 1.0, 0, 0, 0, 0)
		t.position.y = -50.0
		elapsed += DT
	return elapsed


func test_time_to_90_percent_of_top_speed_unchanged() -> void:
	var old_t: float = _time_to_fraction(_old_model(), 0.9)
	var new_t: float = _time_to_fraction(SubPhysicsModel.new(), 0.9)
	expect_near(new_t, old_t, old_t * 0.03, "time to 90%% (%f vs old %f)" % [new_t, old_t])


## Steady yaw rate at full rudder and the pitch rate at full planes, both with
## the flow of the model's own top speed, against the old model at its own.
func _full_speed_rates(t: SubPhysicsModel) -> Vector2:
	t.position = Vector3(0, -50, 0)
	t.tank_water_t = t.displacement_t - t.dry_mass_t - t.payload_t
	var top: float = t.top_forward_speed()
	var yaw: float = 0.0
	var pitch: float = 0.0
	for i: int in range(int(30.0 / DT)):
		t.velocity = t.basis() * Vector3(0, 0, -top)
		t.step(DT, 1.0, 1.0, 0, 0, 0)
		t.position.y = -50.0
	yaw = absf(t.angular_velocity.y)
	var u: SubPhysicsModel = SubPhysicsModel.new()
	u.thrust_accel = t.thrust_accel
	u.drag = t.drag
	u.rudder_authority = t.rudder_authority
	u.planes_authority = t.planes_authority
	u.heel_factor = t.heel_factor
	u.position = Vector3(0, -50, 0)
	u.tank_water_t = u.displacement_t - u.dry_mass_t - u.payload_t
	for i: int in range(int(10.0 / DT)):
		u.velocity = u.basis() * Vector3(0, 0, -top)
		u.step(DT, 1.0, 0, 1.0, 0, 0)
		u.position.y = -50.0
		if i == int(2.0 / DT):
			pitch = absf(u.angular_velocity.x)
	return Vector2(yaw, pitch)


func test_turn_and_pitch_rates_at_full_speed_match_old() -> void:
	var old_r: Vector2 = _full_speed_rates(_old_model())
	var new_r: Vector2 = _full_speed_rates(SubPhysicsModel.new())
	expect_near(new_r.x, old_r.x, old_r.x * 0.05, "yaw rate %f vs old %f" % [new_r.x, old_r.x])
	expect_near(new_r.y, old_r.y, old_r.y * 0.05, "pitch rate %f vs old %f" % [new_r.y, old_r.y])


func test_vertical_drag_retune_leaves_forward_drag_alone() -> void:
	expect_near(m.drag.z, 0.0148, 0.00001, "drag.z as retuned in #1881")
	expect_near(m.drag.x, 0.5, 0.00001, "sideways drag unchanged")
	expect_near(m.top_forward_speed(), 6.75, 0.05, "terminal forward speed")


func test_engine_spools_slowly() -> void:
	_run(1.0, 1.0)
	expect(m.engine < 0.5, "engine should not jump to full (%f)" % m.engine)
	_run(5.0, 1.0)
	expect_near(m.engine, 1.0, 0.001)


func test_astern_is_slower() -> void:
	_run(120.0, -1.0)
	expect(m.forward_speed() < -4.2 and m.forward_speed() > -5.25, "astern speed %f" % m.forward_speed())


func test_thrusters_turn_in_place() -> void:
	_run(10.0, 0.0, 1.0)
	expect(m.angles.y < -deg_to_rad(45.0), "full rudder while stopped turns over 45° in 10 s (%f°)" % rad_to_deg(m.angles.y))
	expect(m.velocity.length() < 0.05, "turning in place doesn't move the sub")


func test_rudder_adds_turn_at_speed() -> void:
	var still: SubPhysicsModel = SubPhysicsModel.new()
	for i: int in range(int(5.0 / DT)):
		still.step(DT, 0.0, 1.0, 0, 0, 0)
	_run(60.0, 1.0)
	var yaw0: float = m.angles.y
	_run(5.0, 1.0, 1.0)
	expect(m.angles.y - yaw0 < still.angles.y - 0.1, "turning is quicker with way on (%f vs %f)" % [m.angles.y - yaw0, still.angles.y])
	expect(m.angles.y - yaw0 < -0.3, "positive rudder turns to starboard (yaw decreases)")


func test_planes_dive_and_pitch_is_limited() -> void:
	_run(60.0, 1.0)
	var y0: float = m.position.y
	_run(30.0, 1.0, 0.0, 1.0)
	expect(m.angles.x < -0.1, "dive planes pitch nose down (%f)" % m.angles.x)
	expect(m.angles.x >= -m.max_pitch - 0.001)
	expect(m.position.y < y0 - 5.0, "diving at speed loses depth (%f)" % (m.position.y - y0))


func test_righting_levels_the_hull() -> void:
	m.angles = Vector3(0.4, 0.0, 0.3)
	_run(40.0)
	expect(absf(m.angles.x) < 0.05 and absf(m.angles.z) < 0.05, "hull should level, got %s" % m.angles)


func test_vent_does_not_flood_while_riding_high() -> void:
	m.position = Vector3(0, 0, 0)
	m.tank_water_t = 0.0
	m.step(DT, 0, 0, 0, 1.0, 0)
	expect_eq(m.tank_water_t, 0.0)


func test_flood_and_blow() -> void:
	m.tank_water_t = 0.0
	_run(10.0, 0.0, 0.0, 0.0, 1.0)
	expect_near(m.tank_water_t, 10.0 * m.flood_rate_t, 0.1, "flooded")
	var air_before: float = m.air_t
	_run(2.0, 0.0, 0.0, 0.0, 0.0, 1.0)
	var blown: float = 2.0 * m.blow_rate_t
	expect_near(m.tank_water_t, 10.0 * m.flood_rate_t - blown, 0.1, "blown")
	expect_near(air_before - m.air_t, blown, 0.1, "air used")


func test_blow_stops_when_air_runs_out() -> void:
	m.air_t = 0.5
	m.tank_water_t = 10.0
	_run(5.0, 0.0, 0.0, 0.0, 0.0, 1.0)
	expect_near(m.tank_water_t, 9.5, 0.01)
	expect_near(m.air_t, 0.0)


func test_floats_at_surface() -> void:
	m.position = Vector3(0, -5, 0)
	m.tank_water_t = 0.0
	_run(60.0)
	expect(m.is_surfaced(), "surfaced, y=%f" % m.position.y)
	expect(m.position.y < 0.0, "a sub rides low in the water")


func test_collide_removes_inward_velocity() -> void:
	m.velocity = Vector3(0, -2, 1)
	var impact: float = m.collide(Vector3.UP)
	expect_near(impact, 2.0)
	expect(m.velocity.y >= 0.0)


func test_blowing_an_empty_tank_uses_no_air() -> void:
	m.tank_water_t = 1.0
	_run(10.0, 0.0, 0.0, 0.0, 0.0, 1.0)
	expect_eq(m.tank_water_t, 0.0)
	expect_near(m.air_capacity_t - m.air_t, 1.0, 0.01, "only the water's worth of air is used")


func test_responsive_speed_up_and_slow_down() -> void:
	# M7: twice as quick to reach speed and to coast down, same top speed.
	var t: float = 0.0
	while m.forward_speed() < 2.5 and t < 120.0:
		m.step(DT, 1.0, 0, 0, 0, 0)
		t += DT
	expect(t < 13.5, "reaches 2.5 m/s in %f s" % t)
	_run(40.0, 1.0)
	_run(10.0, 0.0)
	# Quadratic drag: v = v0 / (1 + k v0 t). With k doubled, ~1.5 m/s after 10 s
	# (it was ~2.0; ~2.4 m/s at the 4.5 m/s top speed of #1330, drag.z being lower). Throttling astern brakes harder still.
	expect(m.forward_speed() < 3.9, "coasts down quickly (%f m/s after 10 s)" % m.forward_speed())


func test_throttle_dead_zone_mapping() -> void:
	var cases: Array[Vector2] = [
		Vector2(0.10, 0.0), Vector2(-0.14, 0.0), Vector2(0.15, 0.0), Vector2(0.575, 0.5),
		Vector2(1.0, 1.0), Vector2(-0.15, 0.0), Vector2(-0.575, -0.5), Vector2(-1.0, -1.0),
	]
	for c: Vector2 in cases:
		expect_near(SubPhysicsModel.throttle_order(c.x, 0.15), c.y, 0.0001)


func test_throttle_dead_zone_configurable() -> void:
	expect_near(SubPhysicsModel.throttle_order(0.3, 0.0), 0.3, 0.0001)
	expect_near(SubPhysicsModel.throttle_order(-0.8, 0.0), -0.8, 0.0001)
	expect_near(SubPhysicsModel.throttle_order(0.3, 0.3), 0.0, 0.0001)
	expect_near(SubPhysicsModel.throttle_order(0.65, 0.3), 0.5, 0.0001)


func test_engine_converges_to_zero_in_dead_band() -> void:
	m.engine = 0.6
	_run(20.0, SubPhysicsModel.throttle_order(0.14, 0.15))
	expect_near(m.engine, 0.0, 0.0001)


func test_bilge_is_uncapped_and_floors_at_zero() -> void:
	expect_near(m.change_bilge(12.0), 12.0, 0.0001)
	expect_near(m.bilge_water_t, 12.0, 0.0001, "above the old 8 t")
	expect_near(m.change_bilge(-100.0), -12.0, 0.0001, "actual change")
	expect_near(m.bilge_water_t, 0.0, 0.0001)


func test_bilge_height_from_tonnage() -> void:
	expect_eq(SubPhysicsModel.bilge_height_m(0.0), 0.0)
	expect(SubPhysicsModel.bilge_height_m(1.0) < SubPhysicsModel.bilge_height_m(2.0), "monotonic")
	var prev: float = 0.0
	for t: float in [0.5, 1.0, 3.0, 8.0, 20.0, 60.0]:
		var h: float = SubPhysicsModel.bilge_height_m(t)
		expect(h > prev, "monotonic at %f t: %f" % [t, h])
		prev = h
	var h3: float = SubPhysicsModel.bilge_height_m(3.0)
	expect(h3 > 0.0 and h3 < 1.0, "3 t height %f" % h3)


func test_bilge_height_follows_hull_section() -> void:
	var full: float = m.floodable_volume_t()
	var hull_h: float = 2.0 * SubLayout.hull_inner_half(0.0).y
	expect_near(SubPhysicsModel.bilge_height_m(full), hull_h, hull_h * 0.03, "full hull fills the inner height")
	# The curved bottom is narrow: the first tonnes rise faster than the same tonnes across the middle.
	var low: float = SubPhysicsModel.bilge_height_m(2.0) - SubPhysicsModel.bilge_height_m(0.0)
	var mid_t: float = full / 2.0
	var mid: float = SubPhysicsModel.bilge_height_m(mid_t + 2.0) - SubPhysicsModel.bilge_height_m(mid_t)
	expect(low > mid, "narrow bottom rises faster: %f vs %f" % [low, mid])
	expect(SubPhysicsModel.bilge_height_m(full * 1.5) > hull_h, "keeps rising past full")


func test_enough_bilge_defeats_blown_tanks() -> void:
	m.tank_water_t = 0.0
	expect(m.buoyancy_accel() > 0.0, "blown tanks rise")
	var reserve_t: float = m.displacement_t - (m.dry_mass_t + m.payload_t)
	m.change_bilge(reserve_t + 2.0)
	expect(m.buoyancy_accel() < 0.0, "flooded sub sinks with tanks blown")
	m.change_bilge(-100.0)
	expect(m.buoyancy_accel() > 0.0, "pumped down it rises again")


func test_hull_bounds_come_from_layout() -> void:
	expect_near(SubPhysicsModel.hull_bottom(), SubLayout.hull_bottom_y(), 0.0001)
	expect_near(SubPhysicsModel.hull_top(), SubLayout.hull_top_y(), 0.0001)
	expect_near(SubPhysicsModel.hull_top() - SubPhysicsModel.hull_bottom(), SubLayout.hull_size().y, 0.0001, "hull height")
	var m: SubPhysicsModel = SubPhysicsModel.new()
	m.position.y = -SubPhysicsModel.hull_top() - 0.01
	expect_eq(m.submerged_fraction(), 1.0)
	expect(not m.is_surfaced(), "just below the surface")
	m.position.y = -SubPhysicsModel.hull_bottom() + 0.01
	expect_eq(m.submerged_fraction(), 0.0)


func test_flood_fills_empty_tank_in_capacity_over_rate() -> void:
	m.tank_water_t = 0.0
	var t: float = m.tank_capacity_t / m.flood_rate_t
	_run(t - 0.5, 0.0, 0.0, 0.0, 1.0, 0.0)
	expect(m.tank_water_t < m.tank_capacity_t - 0.1, "tank should not be full early (%f)" % m.tank_water_t)
	_run(1.0, 0.0, 0.0, 0.0, 1.0, 0.0)
	expect_near(m.tank_water_t, m.tank_capacity_t, 0.001, "tank full after capacity / flood rate")
	expect_near(t, 14.3, 0.5, "full flood time about 14 s")


func test_blow_empties_full_tank_in_capacity_over_rate() -> void:
	m.tank_water_t = m.tank_capacity_t
	var air_before: float = m.air_t
	var t: float = m.tank_capacity_t / m.blow_rate_t
	_run(t - 0.5, 0.0, 0.0, 0.0, 0.0, 1.0)
	expect(m.tank_water_t > 0.1, "tank should not be empty early (%f)" % m.tank_water_t)
	_run(1.0, 0.0, 0.0, 0.0, 0.0, 1.0)
	expect_near(m.tank_water_t, 0.0, 0.001, "tank empty after capacity / blow rate")
	expect_near(air_before - m.air_t, m.tank_capacity_t, 0.001, "air spent equals tank capacity")
	expect_near(t, 7.1, 0.5, "full blow time about 7 s")


func _time_to_speed(thrust: float, drag_z: float, target: float) -> float:
	var x: SubPhysicsModel = SubPhysicsModel.new()
	x.position = Vector3(0, -50, 0)
	x.thrust_accel = thrust
	x.drag.z = drag_z
	var t: float = 0.0
	while x.forward_speed() < target and t < 240.0:
		x.step(DT, 1.0, 0, 0, 0, 0)
		t += DT
	return t


func test_time_to_speed_about_two_thirds_of_before() -> void:
	# Time to a given speed (2.0 m/s): about two thirds of before (#1330).
	# #1881 scaled speeds by 1.5 at the same time constants, so 3.0 m/s now
	# takes as long as 2.0 m/s did then.
	var before: float = _time_to_speed(0.45, 0.0222, 2.0)
	var now: float = _time_to_speed(m.thrust_accel, m.drag.z, 3.0)
	expect_near(now / before, 1.0, 0.05, "time to speed %f s vs %f s" % [now, before])


func _steady_yaw_rate(rudder_auth: float, thruster: float) -> float:
	var x: SubPhysicsModel = SubPhysicsModel.new()
	x.position = Vector3(0, -50, 0)
	x.rudder_authority = rudder_auth
	x.thruster_yaw_accel = thruster
	for i: int in range(int(40.0 / DT)):
		x.step(DT, 0.0, 1.0, 0, 0, 0)
	return absf(x.angular_velocity.y)


func test_steady_yaw_rate_doubled() -> void:
	var now: float = _steady_yaw_rate(m.rudder_authority, m.thruster_yaw_accel)
	var before: float = _steady_yaw_rate(0.02, 0.09)
	expect_near(now / before, 2.0, 0.05, "thruster yaw rate doubled")
	expect_near(m.rudder_authority, 0.04 / 1.5, 0.00001, "rudder authority (per m/s, 1/1.5 since #1881)")
	expect_near(m.thruster_yaw_accel, 0.18, 0.00001, "thruster yaw accel")


func test_pitch_clamps_at_60_degrees() -> void:
	expect_near(m.max_pitch, deg_to_rad(60.0), 0.0001)
	m.angles.x = 1.0
	m.angular_velocity.x = 5.0
	m.step(DT, 0, 0, 0, 0, 0)
	expect_near(m.angles.x, deg_to_rad(60.0), 0.0001, "clamped at +60")
	m.angles.x = -1.0
	m.angular_velocity.x = -5.0
	m.step(DT, 0, 0, 0, 0, 0)
	expect_near(m.angles.x, -deg_to_rad(60.0), 0.0001, "clamped at -60")


func test_neutral_bilge_matches_the_model() -> void:
	expect_near(m.neutral_bilge_t(), m.displacement_t - m.dry_mass_t - m.payload_t, 0.0001)
	expect_near(m.neutral_bilge_t(), m.max_surfaceable_bilge_t(), 0.0001, "equal with no survivors")
	m.survivors_t = 0.3
	expect(m.neutral_bilge_t() > m.max_surfaceable_bilge_t(), "survivors only lower the surfacing limit")


func test_floodable_volume_comes_from_the_hull() -> void:
	var v: float = m.floodable_volume_t()
	expect(v > m.max_surfaceable_bilge_t(), "more than the surfaceable limit")
	var hull: Vector3 = SubLayout.hull_size()
	expect(v < hull.x * hull.y * hull.z, "less than the bounding box")
