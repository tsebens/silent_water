extends TestCase
## HingedHatch: leaf angle, hinge side and the lever. Replication, lamps and clank are in test_hatch.gd.


func _make() -> HingedHatch:
	var h: HingedHatch = HingedHatch.new()
	h.simulate_host = true
	h.leaf = Node3D.new()
	h.add_child(h.leaf)
	runner.add_child(h)
	return h


func _move(h: HingedHatch, to: float) -> void:
	h.begin_interaction()
	h.drive_to(to)
	h.end_interaction()
	h._process(100.0)


func test_leaf_angle_zero_shut_and_open_angle_open() -> void:
	var h: HingedHatch = _make()
	h.request_latch(false)
	expect_near(h.leaf.rotation_degrees.y, 0.0, 0.001, "shut is 0")
	_move(h, 1.0)
	expect_near(h.leaf.rotation_degrees.y, 100.0, 0.001, "open is open_angle_deg")
	expect(h.open_angle_deg >= 95.0, "default opens at least 95")
	_move(h, 0.0)
	expect_near(h.leaf.rotation_degrees.y, 0.0, 0.001, "shut again")
	h.queue_free()


func test_leaf_eases_rather_than_jumps() -> void:
	var h: HingedHatch = _make()
	h.request_latch(false)
	h.begin_interaction()
	h.drive_to(1.0)
	h.end_interaction()
	expect_near(h.leaf.rotation_degrees.y, 0.0, 0.001, "not there yet")
	h._process(0.1)
	var a: float = h.leaf.rotation_degrees.y
	expect(a > 0.0 and a < 100.0, "part way after a short step")
	h.queue_free()


func test_hinge_side_flips_sign() -> void:
	var h: HingedHatch = _make()
	h.request_latch(false)
	h.hinge_side = -1
	_move(h, 1.0)
	expect_near(h.leaf.rotation_degrees.y, -100.0, 0.001, "left hinge swings the other way")
	h.queue_free()


func test_lever_opens_and_closes_through_the_base() -> void:
	var h: HingedHatch = HingedHatch.new()
	h.simulate_host = true
	h.leaf = Node3D.new()
	h.add_child(h.leaf)
	var lever: SwitchLever = SwitchLever.new()
	h.lever = lever
	h.add_child(lever)
	runner.add_child(h)
	h.request_latch(false)
	lever.begin_interaction()
	lever.drive_to(lever.max_value)
	expect(h.is_open(), "lever on opens the hatch")
	lever.drive_to(lever.min_value)
	expect(h.is_closed(), "lever off closes it")
	lever.end_interaction()
	h.queue_free()
