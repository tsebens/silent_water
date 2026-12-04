extends TestCase
## Integration tests for leaks, the bilge pump and the noise sum, in a real
## Game scene, offline (this peer is the host).

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var game: Game
var leaks: LeakSystem
var controller: SubController


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	game.start_session()
	Acoustics.reset()
	leaks = game.get_node("LeakSystem") as LeakSystem
	controller = game.get_node("SubController") as SubController
	controller.model.position = Vector3(0, -40, -100)
	controller.model.tank_water_t = controller.model.tank_capacity_t * 0.5
	leaks.leaks_enabled = true  # most tests need the sources; the default is tested on its own


func after_each() -> void:
	game.end_session()
	game.free()


func _frames(n: int) -> void:
	for i: int in range(n):
		await runner.get_tree().physics_frame


func _open_leak() -> Leak:
	leaks.open_random_leak()
	return game.get_node("Interior/Leaks").get_child(leaks.open_index) as Leak


func test_open_leak_floods_bilge_and_hisses() -> void:
	var leak: Leak = _open_leak()
	expect(leak.is_open)
	expect(leak.spray.emitting, "spray on")
	await _frames(120)
	expect(controller.model.bilge_water_t > 0.03, "bilge %f" % controller.model.bilge_water_t)
	expect(Acoustics.sub_intensity >= LeakSystem.LEAK_INTENSITY * 0.99, "leak should be audible to the noise system")


func test_steady_patch_closes_leak_for_a_long_time() -> void:
	var leak: Leak = _open_leak()
	leak.begin_interaction()
	await _frames(int(60 * (Leak.PATCH_TIME + 0.3)))
	expect(not leak.is_open, "patched")
	expect_eq(leaks.open_index, -1)
	expect(leaks._timer > LeakSystem.PATCH_HOLD_SEC.y - 5.0, "steady patch holds long (%f)" % leaks._timer)
	expect_near(leak.get_value(), 0.0, 0.001, "progress reset")


func test_shaky_patch_holds_briefly() -> void:
	var leak: Leak = _open_leak()
	leak.begin_interaction()
	for i: int in range(int(60 * (Leak.PATCH_TIME + 0.3))):
		leak.drag(Vector2(15, -12))  # ~1150 px/s of shake
		await runner.get_tree().physics_frame
	expect(not leak.is_open)
	expect(leaks._timer < LeakSystem.PATCH_HOLD_SEC.x + 5.0, "shaky patch holds briefly (%f)" % leaks._timer)


func test_letting_go_early_does_not_patch() -> void:
	var leak: Leak = _open_leak()
	leak.begin_interaction()
	await _frames(30)
	leak.end_interaction()
	await _frames(120)
	expect(leak.is_open, "still leaking")
	expect_near(leak.get_value(), 0.0, 0.001)


func test_leak_reopens_after_patch_wears_off() -> void:
	var leak: Leak = _open_leak()
	leak.begin_interaction()
	await _frames(int(60 * (Leak.PATCH_TIME + 0.3)))
	leaks._timer = 0.05
	leaks.mean_interval_sec = 0.01
	await _frames(20)
	expect(leaks.open_index != -1, "the leak recurs")


func test_spontaneous_rate_matches_mean_interval() -> void:
	leaks._timer = 0.0
	leaks._rng.seed = 12345  # deterministic: no random CI flake
	var depth: float = LeakSystem.FLOOR_DEPTH
	var dt: float = 0.5
	var steps: int = 100000
	var hits: int = 0
	for i: int in range(steps):
		if leaks.spontaneous_roll(dt, depth):
			hits += 1
	var expected: float = steps * dt * leaks.spontaneous_rate(depth)
	expect(absf(hits - expected) < 5.0 * sqrt(expected), "hits %d vs expected %f" % [hits, expected])


func test_depth_factor_monotonic_and_deeper_is_likelier() -> void:
	var prev: float = -1.0
	for d: int in range(0, 400, 10):
		var f: float = LeakSystem.depth_factor(float(d))
		expect(f >= prev, "monotonic at %d m" % d)
		prev = f
	expect(LeakSystem.depth_factor(0.0) < LeakSystem.depth_factor(LeakSystem.FLOOR_DEPTH))


func _arm_sources() -> void:
	leaks._timer = 0.0
	leaks.mean_interval_sec = 0.01


func _assert_sources_closed(label: String) -> void:
	var fired: bool = false
	for i: int in range(2000):
		if leaks.spontaneous_roll(1.0, 200.0):
			fired = true
	expect(not fired, "%s: no spontaneous leak" % label)
	leaks._on_hull_strike(LeakSystem.STRIKE_FOR_CERTAIN_LEAK)
	expect_eq(leaks.open_index, -1, "%s: strike opens nothing" % label)
	leaks.try_near_miss_leak(1.0)
	expect_eq(leaks.open_index, -1, "%s: near miss opens nothing" % label)


func test_leaks_off_by_default_and_toggle_gates_every_source() -> void:
	_arm_sources()
	var fresh: LeakSystem = (load("res://src/damage/leak_system.gd") as GDScript).new() as LeakSystem
	expect(not fresh.leaks_enabled, "off by default")
	fresh.free()
	leaks.leaks_enabled = false
	_assert_sources_closed("default")
	leaks.request_leaks_enabled(true)
	expect(leaks.leaks_enabled)
	var fired: bool = false
	for i: int in range(2000):
		if leaks.spontaneous_roll(1.0, 200.0):
			fired = true
	expect(fired, "spontaneous roll can fire")
	leaks._on_hull_strike(LeakSystem.STRIKE_FOR_CERTAIN_LEAK)
	expect(leaks.open_index != -1, "strike opens one")
	leaks._set_leak(-1)
	leaks.try_near_miss_leak(1.0)
	expect(leaks.open_index != -1, "near miss opens one")
	leaks._set_leak(-1)
	leaks.request_leaks_enabled(false)
	_assert_sources_closed("toggled off")


func test_pump_empties_bilge_noisily() -> void:
	controller.model.bilge_water_t = 2.0
	# Flooding trips the BILGE PUMP breaker (M14); reset it, as a crew member would.
	await _frames(2)
	(game.get_node("Interior/PowerSystem") as PowerSystem).set_breaker(PowerSystem.Circuit.BILGE_PUMP, true)
	var pump: Lever = game.get_node("Interior/Stations/Ballast/Panel/BilgeSwitch") as Lever
	pump.host_set_value(1.0)
	await _frames(60)
	expect(controller.model.bilge_water_t < 1.97, "pump removes water (%f)" % controller.model.bilge_water_t)
	expect(Acoustics.sub_db() > 77.0, "pump is loud (%f dB)" % Acoustics.sub_db())


func test_bilge_water_makes_sub_heavier() -> void:
	var before: float = controller.model.buoyancy_accel()
	controller.model.change_bilge(4.0)
	expect(controller.model.buoyancy_accel() < before - 0.2)


func test_generator_full_ahead_is_about_85_db() -> void:
	var power: PowerSystem = game.get_node("Interior/PowerSystem") as PowerSystem
	power.start_generator()
	var throttle: SpringAxis = game.get_node("Interior/Stations/Pilot/Throttle") as SpringAxis
	throttle.host_set_value(1.0)
	await _frames(60 * 12)
	# Generator 0.03 plus the motor, which follows forward speed cubed (#1881):
	# 0.002 at 4.5 m/s, 0.00675 at the 6.75 m/s top speed. About 85 to 85.7 dB.
	var motor: float = 0.002 * pow(absf(controller.speed) / 4.5, 3.0)
	expect_near(Acoustics.sub_db(), NoiseLevel.to_db(0.03 + motor), 1.0)
	expect(not Acoustics.is_masked(), "full ahead is not masked")


func test_quiet_sub_is_masked() -> void:
	await _frames(10)
	expect(Acoustics.is_masked(), "a still sub (%f dB) should hide under the ocean (%f dB)" % [Acoustics.sub_db(), Acoustics.ambient_db()])


func test_max_surfaceable_bilge_is_reserve_buoyancy() -> void:
	var m: SubPhysicsModel = SubPhysicsModel.new()
	expect_near(m.max_surfaceable_bilge_t(), 10.0, 0.001, "default model")
	m.displacement_t = 160.0
	expect_near(m.max_surfaceable_bilge_t(), 160.0 - 139.64 - 0.36, 0.001, "displacement")
	m.dry_mass_t = 140.64
	expect_near(m.max_surfaceable_bilge_t(), 160.0 - 140.64 - 0.36, 0.001, "dry mass")
	m.payload_t = 1.36
	expect_near(m.max_surfaceable_bilge_t(), 160.0 - 140.64 - 1.36, 0.001, "payload")


func test_one_unattended_leak_floods_in_three_to_five_minutes() -> void:
	var m: SubPhysicsModel = SubPhysicsModel.new()
	var t: float = 0.0
	while m.bilge_water_t < m.max_surfaceable_bilge_t() and t < 1000.0:
		m.change_bilge(leaks.leak_flow * 0.1)
		t += 0.1
	expect(t >= 180.0 and t <= 300.0, "time to unsurfaceable %f s" % t)


func test_pump_is_between_one_and_two_leaks() -> void:
	expect(leaks.leak_flow < leaks.pump_flow, "pump beats one leak")
	expect(leaks.pump_flow < 2.0 * leaks.leak_flow, "pump loses to two leaks")


func test_pump_beats_one_leak_but_not_two() -> void:
	var m: SubPhysicsModel = SubPhysicsModel.new()
	m.bilge_water_t = 5.0
	m.change_bilge(leaks.leak_flow * 10.0)
	m.change_bilge(-leaks.pump_flow * 10.0)
	expect_near(m.bilge_water_t, 5.0 + (leaks.leak_flow - leaks.pump_flow) * 10.0, 0.0001)
	expect(m.bilge_water_t < 5.0, "one leak + pump: falling")
	var before: float = m.bilge_water_t
	m.change_bilge(2.0 * leaks.leak_flow * 10.0)
	m.change_bilge(-leaks.pump_flow * 10.0)
	expect(m.bilge_water_t > before, "two leaks + pump: rising")


func _station_node(path: String) -> Node3D:
	return game.get_node("Interior/" + path) as Node3D


func test_ballast_station_is_at_the_program_panel() -> void:
	var fp: Rect2 = SubLayout.footprint(&"ballast")
	for n: String in ["FloodWheel", "BlowWheel", "TankGauge", "AirGauge", "NoiseGauge"]:
		var p: Vector3 = _station_node("Stations/Ballast/Panel/" + n).global_position
		expect(fp.grow(0.3).has_point(Vector2(p.x, p.z)), "%s at the ballast panel (%s)" % [n, p])
		expect(p.y > SubLayout.position(&"ballast").y, "%s above the floor" % n)


func test_engineering_panel_is_at_the_program_panel() -> void:
	var p: Vector3 = _station_node("Stations/Engineering/Panel").position
	expect(SubLayout.footprint(&"engineering").grow(0.3).has_point(Vector2(p.x, p.z)), "engine hum source at the engineering panel (%s)" % p)


func test_bilge_controls_are_on_the_ballast_panel_and_the_hose_reaches_the_well() -> void:
	var fp: Rect2 = SubLayout.footprint(&"ballast")
	for n: String in ["BilgeSwitch", "BilgeGauge", "HandPump"]:
		var p: Vector3 = _station_node("Stations/Ballast/Panel/" + n).global_position
		expect(fp.grow(0.1).has_point(Vector2(p.x, p.z)), "%s on the engineering station (%s)" % [n, p])
		expect(SubLayout.inside_hull(p.x, p.y, p.z), "%s inside the hull (%s)" % [n, p])
	var well: Rect2 = SubLayout.footprint(&"bilge")
	var end: Node3D = _station_node("Stations/Ballast/Hose/Turn")
	var tip: Vector3 = end.global_position - end.global_basis.y * 0.2625
	expect(well.grow(0.05).has_point(Vector2(tip.x, tip.z)), "the hose ends at the bilge well (%s)" % tip)


func test_every_leak_is_inside_the_hull() -> void:
	for leak: Node in game.get_node("Interior/Leaks").get_children():
		var p: Vector3 = (leak as Node3D).position
		expect(SubLayout.inside_hull(p.x, p.y, p.z), "%s inside the hull (%s)" % [leak.name, p])
