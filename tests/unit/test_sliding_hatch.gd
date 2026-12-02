extends TestCase
## SlidingHatch: the leaf pose and click-to-slide.


func _make() -> SlidingHatch:
	var h: SlidingHatch = SlidingHatch.new()
	h.simulate_host = true
	h.leaf = Node3D.new()
	h.leaf.position = Vector3(0.0, 1.0, 0.0)
	h.add_child(h.leaf)
	runner.add_child(h)
	return h


func test_leaf_offset_keeps_rest_pose() -> void:
	var h: SlidingHatch = _make()
	h.request_latch(false)
	h.begin_interaction()
	h.drive_to(0.5)
	expect_near(h.leaf.position.x, h.travel_m * 0.5, 0.0001, "halfway")
	expect_near(h.leaf.position.y, 1.0, 0.0001, "rest height kept")
	h.end_interaction()
	h.queue_free()


func test_click_throws_leaf_when_unlatched() -> void:
	var h: SlidingHatch = _make()
	h.begin_interaction()
	h.click_action()
	h.end_interaction()
	expect(h.is_closed(), "latched: click does nothing")
	h.request_latch(false)
	h.begin_interaction()
	h.click_action()
	h.end_interaction()
	expect(h.is_open(), "click opens")
	h.begin_interaction()
	h.click_action()
	h.end_interaction()
	expect(h.is_closed(), "click closes")
	h.queue_free()


func test_drag_slides_only_when_unlatched() -> void:
	var h: SlidingHatch = _make()
	h.begin_interaction()
	h.drag(Vector2(100, 0))
	expect_eq(h.get_value(), 0.0, "latched drag does nothing")
	h.request_latch(false)
	h.drag(Vector2(100, 0))
	expect(h.get_value() > 0.0, "drag slides it")
	h.end_interaction()
	h.queue_free()
