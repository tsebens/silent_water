extends TestCase
## PressureHatch: the hand wheel. Leaf swing, lamps, clank and replication are in the base tests.


func _make(host: bool = true) -> PressureHatch:
	var h: PressureHatch = PressureHatch.new()
	h.simulate_host = host
	h.leaf = Node3D.new()
	h.add_child(h.leaf)
	h.wheel = Valve.new()
	h.add_child(h.wheel)
	runner.add_child(h)
	return h


func _turn(h: PressureHatch, to: float) -> void:
	h.wheel.begin_interaction()
	h.wheel.drive_to(to)
	h.wheel.end_interaction()
	h._process(100.0)


func test_wheel_opens_and_closes_and_leaf_swings() -> void:
	var h: PressureHatch = _make()
	expect(h.latched, "starts latched")
	_turn(h, h.wheel.max_value)
	expect(h.is_open(), "wheel to the open end opens")
	expect(not h.latched, "the wheel unlatched it")
	expect_near(h.leaf.rotation_degrees.y, h.open_angle_deg, 0.001, "leaf reaches open angle")
	_turn(h, h.wheel.min_value)
	expect(h.is_closed(), "wheel back to the closed end closes")
	expect_near(h.leaf.rotation_degrees.y, 0.0, 0.001, "leaf returns to 0")
	h.queue_free()


func test_opening_ignores_depth() -> void:
	var h: PressureHatch = _make()
	expect(h.is_closed(), "starts shut, with no depth rule consulted")
	_turn(h, h.wheel.max_value)
	expect(h.is_open(), "opens regardless of depth")
	h.queue_free()


func test_client_wheel_turn_is_decided_by_host() -> void:
	var host: PressureHatch = _make(true)
	var client: PressureHatch = _make(false)
	expect(client.latched, "client starts latched until the host says otherwise")
	_turn(host, host.wheel.max_value)
	client._receive_latched(host.latched)
	client._receive_value(host.get_value(), true)
	expect(not client.latched, "client sees the host's unlatch")
	expect(client.is_open(), "client sees the host's open hatch")
	host.queue_free()
	client.queue_free()


func test_wheel_follows_hatch_moved_another_way() -> void:
	var h: PressureHatch = _make()
	h.request_latch(false)
	h.begin_interaction()
	h.drive_to(1.0)
	h.end_interaction()
	expect_near(h.wheel.get_value(), h.wheel.max_value, 0.001, "wheel at open end")
	h.begin_interaction()
	h.drive_to(0.0)
	h.end_interaction()
	expect_near(h.wheel.get_value(), h.wheel.min_value, 0.001, "wheel back at closed end")
	h.queue_free()
