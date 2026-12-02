extends TestCase
## Hatch (via SlidingHatch): latch then slide, lamps, clank loudness, latch replication.

var _t: float = 0.0


func _make(host: bool = true) -> SlidingHatch:
	var h: SlidingHatch = SlidingHatch.new()
	h.simulate_host = host
	h.leaf = Node3D.new()
	h.add_child(h.leaf)
	h.clock = func() -> float: return _t
	runner.add_child(h)
	return h


func _move(h: SlidingHatch, to: float) -> void:
	h.begin_interaction()
	h.drive_to(to)
	h.end_interaction()


func test_latch_then_slide_opens_and_closes() -> void:
	var h: SlidingHatch = _make()
	expect(h.latched and h.is_closed(), "starts latched and shut")
	_move(h, 1.0)
	expect(h.is_closed(), "latched: the leaf cannot slide")
	expect(h.request_latch(false), "unlatched")
	var opened: Array[int] = [0]
	var closed: Array[int] = [0]
	h.hatch_opened.connect(func() -> void: opened[0] += 1)
	h.hatch_closed.connect(func() -> void: closed[0] += 1)
	_move(h, 1.0)
	expect(h.is_open(), "open after unlatching")
	expect_eq(opened[0], 1, "hatch_opened once")
	expect(not h.request_latch(true), "cannot latch while open")
	_move(h, 0.0)
	expect(h.is_closed() and closed[0] == 1, "closed again, hatch_closed once")
	expect(h.request_latch(true) and h.latched, "relatched")
	h.queue_free()


func test_leaf_stops_at_both_ends_and_handedness() -> void:
	var h: SlidingHatch = _make()
	h.travel_m = 0.8
	h.request_latch(false)
	_move(h, 5.0)
	expect_near(h.leaf.position.x, 0.8, 0.0001, "stops at travel_m")
	_move(h, -5.0)
	expect_near(h.leaf.position.x, 0.0, 0.0001, "stops at shut")
	h.handedness = -1
	_move(h, 1.0)
	expect_near(h.leaf.position.x, -0.8, 0.0001, "left-handed slides -X")
	h.queue_free()


func test_latch_replicates_to_client_and_only_host_decides() -> void:
	var host: SlidingHatch = _make(true)
	var client: SlidingHatch = _make(false)
	expect(client.latched, "client starts latched until the host says otherwise")
	host.request_latch(false)
	client._receive_latched(host.latched)
	expect(not client.latched, "client sees unlatched")
	# Late joiner: starts from defaults, then is sent the host's state and value.
	var late: SlidingHatch = _make(false)
	late._receive_latched(host.latched)
	late._receive_value(host.get_value(), true)
	expect(not late.latched, "late joiner gets the latch")
	_move(host, 1.0)
	late._receive_value(host.get_value(), true)
	expect(late.is_open(), "late joiner gets the open state")
	host.queue_free()
	client.queue_free()
	late.queue_free()


func test_lamps_are_exclusive() -> void:
	var h: SlidingHatch = _make()
	var cl: IndicatorLamp = IndicatorLamp.new()
	var ol: IndicatorLamp = IndicatorLamp.new()
	h.closed_lamp = cl
	h.open_lamp = ol
	h.request_latch(false)
	for v: float in [0.0, 0.3, 1.0, 0.5, 0.0]:
		_move(h, v)
		expect(h.closed_lit() != h.open_lit(), "exactly one lamp bool at %s" % v)
		expect_eq(h.closed_lit(), h.is_closed(), "closed lamp only when shut at %s" % v)
		expect_eq(cl.lit, h.closed_lit(), "lamp node follows")
		expect_eq(ol.lit, h.open_lit(), "open lamp node follows")
	h.queue_free()
	cl.free()
	ol.free()


func test_one_clank_per_move_and_rushed_is_louder() -> void:
	var h: SlidingHatch = _make()
	h.emitter = SoundEmitter.new()
	h.emitter.sound_type = load("res://src/noise/sound_types/hatch_clank.tres") as SoundType
	h.emitter.field_events = false
	h.add_child(h.emitter)
	h.request_latch(false)
	var scales: Array[float] = []
	h.clanked.connect(func(s: float) -> void: scales.append(s))
	_t = 0.0
	_move(h, 0.4)
	_t = 0.5
	_move(h, 1.0)
	expect_eq(scales.size(), 1, "one clank for a rushed move")
	_t = 10.0
	_move(h, 0.5)
	_t = 14.0
	_move(h, 0.0)
	expect_eq(scales.size(), 2, "one clank for a slow move")
	expect(scales[0] > scales[1], "rushed %s louder than slow %s" % [scales[0], scales[1]])
	_move(h, 0.1)
	_move(h, 0.0)
	expect_eq(scales.size(), 2, "returning to the same end is not a move")
	h.queue_free()


func test_gate_follows_open_state() -> void:
	var h: SlidingHatch = _make()
	var transit: ClimbTransit = ClimbTransit.new()
	transit.gate = h.gate()
	runner.add_child(transit)
	expect(not transit.is_open(), "shut hatch blocks the ladder")
	h.request_latch(false)
	_move(h, 1.0)
	expect(transit.is_open(), "open hatch passes")
	h.queue_free()
	transit.queue_free()
