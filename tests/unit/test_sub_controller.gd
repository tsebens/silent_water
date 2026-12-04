extends TestCase
## Integration tests for the host SubController in a real Game scene, offline.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var game: Game
var controller: SubController
var strikes: Array[float] = []


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	controller = game.get_node("SubController") as SubController
	runner.add_child(game)
	game.start_session()
	strikes.clear()
	controller.hull_strike.connect(func(speed: float) -> void: strikes.append(speed))


func after_each() -> void:
	game.end_session()
	game.free()


func _physics_frames(n: int) -> void:
	for i: int in range(n):
		await runner.get_tree().physics_frame


func test_sinking_sub_strikes_and_rests_on_the_ground() -> void:
	# Over the start point's ground, 10 m up.
	var site: TerrainSite = game.get_node("World/Site") as TerrainSite
	var at: Vector3 = site.start_point()
	var ground: float = site.height_at(at.x, at.z)
	controller.model.position = Vector3(at.x, ground + 10.0, at.z)
	controller.model.tank_water_t = controller.model.tank_capacity_t
	await _physics_frames(60 * 20)
	expect(strikes.size() > 0, "expected a hull strike on the ground")
	# The hull bottom is 0.4 m below the origin.
	# The hull's lowest point is 1 m below the sub's origin.
	expect(controller.model.position.y > ground - 0.5, "sub sank through the ground to %f (ground %f)" % [controller.model.position.y, ground])
	expect(absf(controller.model.velocity.y) < 0.1, "sub should come to rest, vy=%f" % controller.model.velocity.y)


func test_sub_starts_over_the_site_start_point_outside_the_territory() -> void:
	var site: TerrainSite = game.get_node("World/Site") as TerrainSite
	var at: Vector3 = site.start_point()
	expect_near(controller.start_position.x, at.x, 0.001)
	expect_near(controller.start_position.z, at.z, 0.001)
	expect_eq(controller.start_position.y, 0.0, "it starts at the surface")
	expect(not site.in_territory(at.x, at.z), "the start is outside the apex territory")
	# Shallowest ground: at least as shallow as the median cell.
	var data: PackedFloat32Array = site.output.height.data.duplicate()
	data.sort()
	expect(at.y >= data[data.size() / 2], "over shallow ground (%f)" % at.y)


func test_throttle_drives_engine() -> void:
	var throttle: SpringAxis = game.get_node("Interior/Stations/Pilot/Throttle") as SpringAxis
	throttle.host_set_value(1.0)
	await _physics_frames(60 * 3)
	expect(controller.engine_output > 0.4, "engine output %f" % controller.engine_output)
	expect(controller.speed > 0.0, "sub should be moving ahead")


func test_readouts_track_model() -> void:
	controller.model.position = Vector3(0, -22.5, 0)
	controller.model.tank_water_t = controller.model.tank_capacity_t * 0.5
	await _physics_frames(2)
	expect_near(controller.depth, 22.5, 0.5)


func test_pilot_gauge_readouts_resolve_to_model() -> void:
	var planes: SpringAxis = game.get_node("Interior/Stations/Pilot/Planes") as SpringAxis
	var throttle: SpringAxis = game.get_node("Interior/Stations/Pilot/Throttle") as SpringAxis
	planes.host_set_value(1.0)
	throttle.host_set_value(1.0)
	await _physics_frames(60 * 3)
	expect(absf(controller.model.velocity.y) > 0.001, "expected vertical motion, vy=%f" % controller.model.velocity.y)
	expect_near(controller.readout(&"vertical_speed"), controller.model.velocity.y, 0.001)
	expect_near(controller.readout(&"buoyancy"), controller.model.buoyancy_accel(), 0.001)
	expect_near(controller.readout(&"engine_output"), controller.model.engine, 0.001)


func test_engine_output_zero_in_dead_band() -> void:
	var throttle: SpringAxis = game.get_node("Interior/Stations/Pilot/Throttle") as SpringAxis
	throttle.host_set_value(controller.throttle_dead_zone * 0.5)
	await _physics_frames(60 * 3)
	expect_near(controller.readout(&"engine_output"), controller.model.engine, 0.001)
	expect_near(controller.readout(&"engine_output"), 0.0, 0.001, "dead band reads zero")


func test_blow_is_silent_with_the_tanks_empty() -> void:
	controller.blow_valve.host_set_value(1.0)
	controller.model.tank_water_t = 0.0
	expect_eq(controller.blow_intensity(), 0.0)
	expect_eq(controller.noise_breakdown()["blowing ballast"], 0.0)
	controller.model.tank_water_t = controller.model.tank_capacity_t * 0.5
	expect(controller.blow_intensity() > 0.0, "blowing with water in the tank is audible")


func test_flood_is_silent_with_the_tanks_full() -> void:
	controller.flood_valve.host_set_value(1.0)
	controller.model.tank_water_t = controller.model.tank_capacity_t
	expect_eq(controller.flood_intensity(), 0.0)
	controller.model.tank_water_t = controller.model.tank_capacity_t * 0.5
	expect(controller.flood_intensity() > 0.0, "flooding with room left is audible")


func test_sub_audio_loops_stay_off_at_the_end_stops() -> void:
	AudioBuses.ensure()
	var audio: SubAudio = SubAudio.new()
	audio.controller = controller
	audio.blow_point = Node3D.new()
	audio.flood_point = Node3D.new()
	audio.add_child(audio.blow_point)
	audio.add_child(audio.flood_point)
	runner.add_child(audio)
	controller.blow_valve.host_set_value(1.0)
	controller.flood_valve.host_set_value(1.0)
	controller.model.tank_water_t = 0.0
	audio._drive(audio._blow, controller.blow_intensity())
	expect(not audio._blow.playing, "blow loop off with empty tanks")
	controller.model.tank_water_t = controller.model.tank_capacity_t
	audio._drive(audio._flood, controller.flood_intensity())
	expect(not audio._flood.playing, "flood loop off with full tanks")
	audio.queue_free()


func test_engine_intensity_follows_speed_without_power_system() -> void:
	var c: SubController = SubController.new()
	c.enabled = false
	runner.add_child(c)
	var power: PowerSystem = c.power_system()
	if power != null:
		power.remove_from_group(PowerSystem.GROUP)
		c._power = null
	expect_eq(c.power_system(), null, "no power system")
	c.engine_output = 0.5
	c.speed = 4.5
	var at_ref: float = c.engine_intensity()
	expect_near(at_ref, SubController.ENGINE_IDLE_INTENSITY + SubController.ENGINE_FULL_INTENSITY, 1e-9)
	c.speed = 6.75
	expect_near(c.engine_intensity() - SubController.ENGINE_IDLE_INTENSITY, SubController.ENGINE_FULL_INTENSITY * 3.375, 1e-9, "x3.375 at top speed")
	c.free()
	if power != null:
		power.add_to_group(PowerSystem.GROUP)
