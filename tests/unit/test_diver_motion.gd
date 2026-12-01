extends TestCase
## Diver motion: heavy-boot walking, slopes, steps, bursts, and the tuning Resource.

var t: DiverMotionTuning
var d: DiverMotion


func before_each() -> void:
	t = load("res://src/player/diver_motion_tuning.tres") as DiverMotionTuning
	d = DiverMotion.new(t, DiveSuitModel.new())


func test_accelerates_by_tuned_value() -> void:
	d.step(0.1, Vector2(0, -1))
	expect_near(d.velocity.length(), t.acceleration * 0.1, 0.001)


func test_speed_never_exceeds_walk_speed() -> void:
	for i in 600:
		d.step(0.05, Vector2(1, -1))
	expect_near(d.velocity.length(), t.walk_speed, 0.001)
	expect(d.velocity.length() <= t.walk_speed + 0.0001, "capped")


func test_decelerates_by_tuned_value() -> void:
	d.velocity = Vector3(0, 0, -2.0)
	d.step(0.1, Vector2.ZERO)
	expect_near(d.velocity.length(), 2.0 - t.deceleration * 0.1, 0.001)


func test_slope_slows_uphill_and_speeds_downhill() -> void:
	var n: Vector3 = Vector3(0.0, cos(0.4), sin(0.4))  # downhill is +Z
	var up: float = d.slope_factor(Vector3(0, 0, -1), n)
	var down: float = d.slope_factor(Vector3(0, 0, 1), n)
	expect(up < 1.0 and down > 1.0, "uphill slower, downhill faster")
	expect_near(up, clampf(1.0 - sin(0.4) * 1.5, 0.35, 1.4), 0.001)
	expect_near(d.slope_factor(Vector3(0, 0, -1), Vector3.UP), 1.0)


func test_step_up_to_height_only() -> void:
	expect(d.step_up(t.step_up_height), "tuned height taken")
	expect_near(d.position.y, t.step_up_height)
	d.position = Vector3.ZERO
	expect(not d.step_up(t.step_up_height + 0.01), "higher refused")
	expect_near(d.position.y, 0.0)


func test_bursts_spend_exact_air() -> void:
	var start: float = d.suit.air
	expect(d.burst_up(), "up")
	expect_near(d.suit.air, start - t.burst_up_air_cost)
	d.cooldown_left = 0.0
	expect(d.burst_forward(), "forward")
	expect_near(d.suit.air, start - t.burst_up_air_cost - t.burst_forward_air_cost)
	expect(d.velocity.length() > 0.0, "moving")


func test_bursts_do_nothing_when_air_short() -> void:
	d.suit.air = t.burst_up_air_cost - 1.0
	expect(not d.burst_up(), "up refused")
	d.suit.air = t.burst_forward_air_cost - 1.0
	expect(not d.burst_forward(), "forward refused")
	expect_near(d.suit.air, t.burst_forward_air_cost - 1.0)
	expect_near(d.velocity.length(), 0.0)
	expect_near(d.cooldown_left, 0.0)


func test_cooldown_refuses_second_burst() -> void:
	expect(d.burst_up(), "first")
	var air: float = d.suit.air
	expect(not d.burst_up(), "refused during cooldown")
	expect_near(d.suit.air, air)
	d.step(t.burst_cooldown + 0.01, Vector2.ZERO)
	expect(d.burst_up(), "allowed after cooldown")


func test_rise_cap_holds_when_chained() -> void:
	var peak: float = 0.0
	for i in 400:
		d.burst_up()
		d.step(0.05, Vector2.ZERO)
		peak = maxf(peak, d.position.y)
	expect(peak <= t.rise_cap + 0.0001, "never above the cap")
	expect(peak > 0.5, "did rise")


func test_sinks_back_at_tuned_rate() -> void:
	d.position.y = 1.0
	d.velocity = Vector3.ZERO
	d.grounded = false
	d.position.y = 1.5
	d.velocity.y = -t.sink_rate
	d.step(0.1, Vector2.ZERO)
	expect_near(d.velocity.y, -t.sink_rate, 0.001)
	for i in 200:
		d.step(0.1, Vector2.ZERO)
	expect_near(d.position.y, 0.0)
	expect(d.grounded, "back on the seabed")


func test_default_preset_loads_and_round_trips() -> void:
	expect(t != null, "preset loads")
	var c: DiverMotionTuning = DiverMotionTuning.new()
	for prop in c.get_property_list():
		if prop["usage"] & PROPERTY_USAGE_STORAGE and prop["type"] == TYPE_FLOAT:
			c.set(prop["name"], c.get(prop["name"]) + 0.123)
	var path: String = "user://diver_motion_tuning_test.tres"
	expect_eq(ResourceSaver.save(c, path), OK)
	var back: DiverMotionTuning = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as DiverMotionTuning
	var n: int = 0
	for prop in c.get_property_list():
		if prop["usage"] & PROPERTY_USAGE_STORAGE and prop["type"] == TYPE_FLOAT:
			expect_near(back.get(prop["name"]), c.get(prop["name"]), 0.0001, prop["name"])
			n += 1
	expect(n >= 18, "every value checked")
