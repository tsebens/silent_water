extends TestCase
## Splicing breaks: durations, seeded shock rolls, completion, the splice point and the diver's suit.


func _record(broken: bool = true) -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2, 3]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		r.junctions.append(j)
	_line(r, 10, 1, 2, -1.0)
	_line(r, 11, 2, 3, 5.0 if broken else -1.0)
	var s: NetworkSource = NetworkSource.new()
	s.id = 1
	s.junction_id = 1
	s.strength = 100.0
	r.sources.append(s)
	return r


func _line(r: NetworkRecord, id: int, a: int, b: int, break_at: float) -> void:
	var l: NetworkLine = NetworkLine.new()
	l.id = id
	l.from_junction = a
	l.to_junction = b
	l.break_at_m = break_at
	l.polyline = PackedVector3Array([Vector3.ZERO, Vector3(10, 0, 0)])
	r.lines.append(l)
	var j: NetworkJunction = r.junction(a)
	j.line_ids.append(id)
	j.breaker_states.append(NetworkJunction.BreakerState.CLOSED)


func _make() -> NetworkSystem:
	var n: NetworkSystem = NetworkSystem.new()
	n.setup(_record())
	n.attach_site(9, 3)
	return n


func test_live_splice_is_faster_than_dead() -> void:
	var n: NetworkSystem = _make()
	expect(n.splice_is_live(11))
	var live: float = n.splice_seconds(11)
	n.request_switch(10, false)  # nothing live upstream of line 11
	expect(not n.splice_is_live(11))
	expect(live < n.splice_seconds(11))
	n.free()


func test_breaker_off_makes_it_dead() -> void:
	var n: NetworkSystem = _make()
	n.request_switch(11, false)
	expect(not n.splice_is_live(11))
	n.free()


func test_dead_splice_never_shocks() -> void:
	var t: NetworkRuntimeTuning = NetworkRuntimeTuning.new()
	t.shock_odds = 1.0
	for seed_value: int in 50:
		expect_near(LineSplice.shock_severity(t, false, seed_value, 11), 0.0)
	expect_near(LineSplice.shock_severity(t, true, 1, 11), t.shock_severity)


func test_shock_roll_is_seeded_and_follows_odds() -> void:
	var t: NetworkRuntimeTuning = NetworkRuntimeTuning.new()
	t.shock_odds = 0.5
	var a: Array = []
	var b: Array = []
	var hits: int = 0
	for i: int in 200:
		var x: float = LineSplice.shock_severity(t, true, 7, i)
		a.append(x)
		b.append(LineSplice.shock_severity(t, true, 7, i))
		if x > 0.0:
			hits += 1
	expect_eq(a, b)
	expect(hits > 60 and hits < 140, "about half shock")
	t.shock_odds = 0.0
	expect_near(LineSplice.shock_severity(t, true, 7, 3), 0.0)


func test_completed_splice_makes_whole_and_merges() -> void:
	var n: NetworkSystem = _make()
	expect(not n.site_is_powered(9))
	expect(not n.graph.same_subnetwork(2, 3))
	var seen: Array = []
	n.line_spliced.connect(func(l: int, _p: int, live: bool) -> void: seen.append([l, live]))
	n.request_splice(11)
	expect(n.graph.is_line_whole(11))
	expect(n.graph.same_subnetwork(1, 3))
	expect(n.site_is_powered(9))
	expect_eq(seen, [[11, true]])
	expect(not n.splice_is_broken(11))
	n.request_splice(11)
	expect_eq(seen.size(), 1)
	n.free()


func test_splice_replicates() -> void:
	var host: NetworkSystem = _make()
	var client: NetworkSystem = _make()
	host.request_splice(11)
	client.apply_snapshot(host.snapshot())
	expect(client.graph.is_line_whole(11))
	expect(client.site_is_powered(9))
	host.free()
	client.free()


func test_client_request_is_forwarded_to_host() -> void:
	var client: NetworkSystem = _make()
	client.simulate_client = true
	var sent: Array = []
	client.request_sender = func(kind: int, line: int, on: bool) -> void: sent.append([kind, line, on])
	client.request_splice(11)
	expect_eq(sent, [[3, 11, true]])
	expect(client.splice_is_broken(11), "client does not simulate")
	client.free()


func test_live_shock_reaches_the_suit_with_tuned_severity() -> void:
	var n: NetworkSystem = _make()
	n.tuning = NetworkRuntimeTuning.new()
	n.tuning.shock_odds = 1.0
	n.tuning.shock_severity = 0.6
	var m: DiveSuitModel = DiveSuitModel.new(load("res://src/life_support/dive_suit_params.tres") as DiveSuitParams)
	m.set_worn(true)
	var air: float = m.air
	n.suit_resolver = func() -> DiveSuitModel: return m
	var got: Array = []
	n.diver_shocked.connect(func(s: float) -> void: got.append(s))
	n.request_splice(11)
	expect_eq(got, [0.6])
	expect(m.air < air and m.is_staggered(), "suit shocked")
	var ref: DiveSuitModel = DiveSuitModel.new(m.params)
	ref.set_worn(true)
	ref.apply_shock(0.6)
	expect_near(m.air, ref.air)
	n.free()


func test_dead_splice_leaves_the_suit_alone() -> void:
	var n: NetworkSystem = _make()
	n.tuning = NetworkRuntimeTuning.new()
	n.tuning.shock_odds = 1.0
	n.request_switch(10, false)
	var m: DiveSuitModel = DiveSuitModel.new(load("res://src/life_support/dive_suit_params.tres") as DiveSuitParams)
	m.set_worn(true)
	var air: float = m.air
	n.suit_resolver = func() -> DiveSuitModel: return m
	n.request_splice(11)
	expect_near(m.air, air)
	expect(n.graph.is_line_whole(11))
	n.free()


class StubSystem:
	extends Node
	var broken: bool = true
	var live: bool = true
	var log: Array = []

	func splice_is_broken(_l: int) -> bool:
		return broken

	func splice_seconds(_l: int) -> float:
		return 1.0 if live else 4.0

	func request_splice(l: int) -> void:
		log.append(l)
		broken = false


func test_holding_the_point_requests_a_splice() -> void:
	var sys: StubSystem = StubSystem.new()
	runner.add_child(sys)
	var p: SplicePoint = SplicePoint.new()
	p.line_id = 11
	p.system = sys
	runner.add_child(p)
	p.refresh()
	expect(p.is_broken)
	p.begin_interaction()
	p._physics_process(0.5)
	expect(sys.log.is_empty(), "not long enough yet")
	expect_near(p.get_value(), 0.5)
	p._physics_process(0.6)
	expect_eq(sys.log, [11])
	expect(not p.is_held_locally())
	p.queue_free()
	sys.queue_free()


func test_releasing_early_resets_and_requests_nothing() -> void:
	var sys: StubSystem = StubSystem.new()
	runner.add_child(sys)
	var p: SplicePoint = SplicePoint.new()
	p.line_id = 11
	p.system = sys
	runner.add_child(p)
	p.refresh()
	p.begin_interaction()
	p._physics_process(0.5)
	p.end_interaction()
	expect(sys.log.is_empty())
	expect_near(p.get_value(), 0.0)
	p.queue_free()
	sys.queue_free()


func test_break_spark_sits_at_the_break() -> void:
	var r: NetworkRecord = _record()
	var b: BreakSpark = BreakSpark.at_break(r.line(11))
	expect(b != null)
	expect_eq(b.line_id, 11)
	expect_near(b.position.x, 5.0)
	b.free()
	expect(BreakSpark.at_break(r.line(10)) == null)
