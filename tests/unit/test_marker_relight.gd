extends TestCase
## MarkerRelight: order from the live end, one marker per step, at the tuned speed.


func test_order_from_start_and_from_end() -> void:
	expect_eq(MarkerRelight.order(4, true), PackedInt32Array([0, 1, 2, 3]))
	expect_eq(MarkerRelight.order(4, false), PackedInt32Array([3, 2, 1, 0]))


func test_one_marker_per_step_at_rate() -> void:
	var r: MarkerRelight = MarkerRelight.new(3, 2.0, true)  # a step every 0.5 s
	r.start()
	expect_eq(r.lit_count(), 0)
	expect_eq(r.advance(0.4).size(), 0)
	expect_eq(r.advance(0.2), PackedInt32Array([0]))
	expect(r.is_lit(0) and not r.is_lit(1))
	expect_eq(r.advance(0.5), PackedInt32Array([1]))
	expect_eq(r.advance(0.5), PackedInt32Array([2]))
	expect(not r.is_running())
	expect_eq(r.lit_count(), 3)


func test_large_delta_lights_in_order() -> void:
	var r: MarkerRelight = MarkerRelight.new(4, 1.0, true)
	r.start()
	expect_eq(r.advance(2.5), PackedInt32Array([0, 1]))
	expect_eq(r.advance(1.5), PackedInt32Array([2, 3]))


func test_live_end_last_runs_backwards() -> void:
	var r: MarkerRelight = MarkerRelight.new(3, 1.0, false)
	r.start()
	expect_eq(r.advance(1.0), PackedInt32Array([2]))
	expect(r.is_lit(2) and not r.is_lit(0))
	expect_eq(r.advance(2.0), PackedInt32Array([1, 0]))


func test_rate_follows_tuning() -> void:
	var t: NetworkRuntimeTuning = NetworkRuntimeTuning.new()
	t.relight_markers_per_second = 10.0
	var r: MarkerRelight = MarkerRelight.new(5, t.relight_markers_per_second, true)
	r.start()
	expect_eq(r.advance(0.31).size(), 3)


func test_set_all_and_empty() -> void:
	var r: MarkerRelight = MarkerRelight.new(2, 4.0, true)
	r.set_all(true)
	expect(r.is_lit(0) and r.is_lit(1) and not r.is_running())
	r.set_all(false)
	expect(not r.is_lit(0))
	var e: MarkerRelight = MarkerRelight.new(0, 4.0, true)
	e.start()
	expect(not e.is_running())


func test_view_relights_through_graph_change() -> void:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		r.junctions.append(j)
	var l: NetworkLine = NetworkLine.new()
	l.id = 10
	l.from_junction = 1
	l.to_junction = 2
	l.break_at_m = 1.0
	l.markers = PackedVector3Array([Vector3.ZERO, Vector3(1, 0, 0), Vector3(2, 0, 0)])
	r.lines.append(l)
	var net: NetworkSystem = NetworkSystem.new()
	net.setup(r)
	var view: RouteMarkerView = RouteMarkerView.new()
	view.line_id = 10
	view.bind(net.graph, net.tuning)
	expect_eq(view.relight.lit_count(), 0)
	net.graph.set_line_broken(10, false)
	view._on_changed()
	expect(view.relight.is_running())
	view.relight.advance(1.0 / net.tuning.relight_markers_per_second + 0.001)
	expect(view.relight.is_lit(0) and not view.relight.is_lit(1), "lights from the live end")
	view.free()
	net.free()
