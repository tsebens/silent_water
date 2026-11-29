extends TestCase
## NetworkSystem: breaker transitions, snapshots, site_powered and the breaker bay.

const B := NetworkSystem.BreakerState


## Junctions 1-2 (line 10: 1->2) and 3-4 (line 11: 3->4), plus 2->3 (line 12). Source 100 at junction 1; every breaker starts on, so all four junctions are live.
func _record(state12: int = NetworkJunction.BreakerState.CLOSED) -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2, 3, 4]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		r.junctions.append(j)
	_line(r, 10, 1, 2, NetworkJunction.BreakerState.CLOSED)
	_line(r, 12, 2, 3, state12)
	_line(r, 11, 3, 4, NetworkJunction.BreakerState.CLOSED)
	var s: NetworkSource = NetworkSource.new()
	s.id = 1
	s.junction_id = 1
	s.strength = 100.0
	r.sources.append(s)
	return r


func _line(r: NetworkRecord, id: int, a: int, b: int, state: int) -> void:
	var l: NetworkLine = NetworkLine.new()
	l.id = id
	l.from_junction = a
	l.to_junction = b
	r.lines.append(l)
	var j: NetworkJunction = r.junction(a)
	j.line_ids.append(id)
	j.breaker_states.append(state)


func _make(state12: int = NetworkJunction.BreakerState.CLOSED) -> NetworkSystem:
	var n: NetworkSystem = NetworkSystem.new()
	n.setup(_record(state12))
	n.attach_site(7, 2)
	n.attach_site(8, 4)
	return n


func test_initial_state_from_record() -> void:
	var n: NetworkSystem = _make(NetworkJunction.BreakerState.TRIPPED)
	expect_eq(n.breaker_state(10), B.ON)
	expect_eq(n.breaker_state(12), B.TRIPPED)
	expect(n.site_is_powered(7))
	expect(not n.site_is_powered(8))
	n.free()


func test_switch_off_and_on() -> void:
	var n: NetworkSystem = _make()
	n.request_switch(10, false)
	expect_eq(n.breaker_state(10), B.OFF)
	expect(not n.site_is_powered(7))
	n.request_switch(10, true)
	expect_eq(n.breaker_state(10), B.ON)
	expect(n.site_is_powered(7))
	n.free()


func test_reset_only_from_tripped() -> void:
	var n: NetworkSystem = _make(NetworkJunction.BreakerState.TRIPPED)
	n.request_reset(10)
	expect_eq(n.breaker_state(10), B.ON, "reset on an ON breaker changes nothing")
	n.request_switch(10, false)
	n.request_reset(10)
	expect_eq(n.breaker_state(10), B.OFF, "reset does nothing to an OFF breaker")
	n.request_switch(12, true)
	expect_eq(n.breaker_state(12), B.TRIPPED, "switch does not clear a trip")
	n.request_reset(12)
	expect_eq(n.breaker_state(12), B.ON)
	n.free()


func test_replace_only_from_blown_and_consumes_a_breaker() -> void:
	var n: NetworkSystem = _make(NetworkJunction.BreakerState.BLOWN)
	var used: Array[int] = [0]
	n.consume_carried_breaker = func() -> bool:
		used[0] += 1
		return true
	n.request_replace(10)
	expect_eq(n.breaker_state(10), B.ON)
	expect_eq(used[0], 0, "nothing consumed for a non-blown breaker")
	n.request_switch(12, true)
	expect_eq(n.breaker_state(12), B.BLOWN, "switch does not clear a blow")
	n.request_reset(12)
	expect_eq(n.breaker_state(12), B.BLOWN, "reset does not clear a blow")
	n.request_replace(12)
	expect_eq(n.breaker_state(12), B.ON)
	expect_eq(used[0], 1)
	n.free()


func test_replace_needs_a_carried_breaker() -> void:
	var n: NetworkSystem = _make(NetworkJunction.BreakerState.BLOWN)
	n.request_replace(12)
	expect_eq(n.breaker_state(12), B.BLOWN, "no hook, no replacement")
	n.consume_carried_breaker = func() -> bool: return false
	n.request_replace(12)
	expect_eq(n.breaker_state(12), B.BLOWN)
	n.free()


func test_snapshot_round_trips_with_same_subnetworks() -> void:
	var host: NetworkSystem = _make()
	host.request_switch(12, false)
	var client: NetworkSystem = _make()
	client.apply_snapshot(host.snapshot())
	expect_eq(client.snapshot(), host.snapshot())
	for j: int in [1, 2, 3, 4]:
		expect_eq(client.graph.subnetwork_of(j), host.graph.subnetwork_of(j))
	expect_eq(client.graph.subnetwork_count(), host.graph.subnetwork_count())
	expect(not client.graph.same_subnetwork(2, 3))
	host.free()
	client.free()


func test_site_powered_fires_on_change_only() -> void:
	var n: NetworkSystem = _make()
	var log: Array = []
	n.site_powered.connect(func(site: int, p: bool) -> void: log.append([site, p]))
	n.request_switch(10, true)  # already on
	expect_eq(log.size(), 0, "no-op request is silent")
	n.request_switch(11, false)  # site 8 (junction 4) loses power
	expect_eq(log, [[8, false]])
	log.clear()
	n.request_switch(11, false)
	expect_eq(log.size(), 0, "repeat is silent")
	n.request_switch(11, true)
	expect_eq(log, [[8, true]])
	log.clear()
	n.request_switch(12, false)
	expect_eq(log, [[8, false]])
	log.clear()
	n.request_switch(10, false)
	expect_eq(log, [[7, false]])
	n.request_switch(10, true)
	expect_eq(log, [[7, false], [7, true]])
	n.free()


func test_site_powered_fires_on_snapshot() -> void:
	var host: NetworkSystem = _make()
	host.request_switch(10, false)
	var client: NetworkSystem = _make()
	var log: Array = []
	client.site_powered.connect(func(site: int, p: bool) -> void: log.append([site, p]))
	client.apply_snapshot(host.snapshot())
	expect_eq(log, [[7, false], [8, false]])
	client.apply_snapshot(host.snapshot())
	expect_eq(log.size(), 2, "a repeated snapshot is silent")
	host.free()
	client.free()


func test_nothing_trips_a_breaker() -> void:
	var n: NetworkSystem = _make()
	for i: int in 5:
		for id: int in n.line_ids():
			n.request_switch(id, i % 2 == 0)
			n.request_reset(id)
			n.request_replace(id)
	for id: int in n.line_ids():
		var s: int = n.breaker_state(id)
		expect(s == B.ON or s == B.OFF, "line %d is on or off" % id)
	var t: NetworkSystem = _make(NetworkJunction.BreakerState.TRIPPED)
	t.request_switch(12, true)
	t.request_switch(12, false)
	expect_eq(t.breaker_state(12), B.TRIPPED, "a trip is only cleared by a reset")
	n.free()
	t.free()


class StubSystem:
	extends Node
	var state: int = NetworkSystem.BreakerState.ON
	var log: Array = []

	func breaker_state(_line: int) -> int:
		return state

	func request_switch(line: int, on: bool) -> void:
		log.append(["switch", line, on])

	func request_reset(line: int) -> void:
		log.append(["reset", line])

	func request_replace(line: int) -> void:
		log.append(["replace", line])


func test_bay_calls_matching_request() -> void:
	var stub: StubSystem = StubSystem.new()
	runner.add_child(stub)
	var bay: BreakerBay = BreakerBay.new()
	bay.line_id = 12
	bay.system = stub
	runner.add_child(bay)
	var expected: Dictionary = {
		B.ON: ["switch", 12, false],
		B.OFF: ["switch", 12, true],
		B.TRIPPED: ["reset", 12],
		B.BLOWN: ["replace", 12],
	}
	for s: int in expected:
		stub.state = s
		stub.log.clear()
		bay.begin_interaction()
		expect_eq(stub.log, [expected[s]], "state %d" % s)


func test_bay_scene_loads() -> void:
	var bay: Node = (load("res://src/network/breaker_bay.tscn") as PackedScene).instantiate()
	expect(bay is BreakerBay)
	bay.free()
