extends TestCase
## NetworkConnection and its use by NetworkSystem and PowerSystem: connect, charge rate, replication.

const J := NetworkJunction.BreakerState


## Junctions 1-2 (line 10) and 3-4 (line 11), joined by line 12 (2->3). Source of `strength` at junction 1.
func _record(strength: float = 400.0) -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2, 3, 4]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		r.junctions.append(j)
	_line(r, 10, 1, 2)
	_line(r, 12, 2, 3)
	_line(r, 11, 3, 4)
	var s: NetworkSource = NetworkSource.new()
	s.id = 1
	s.junction_id = 1
	s.strength = strength
	r.sources.append(s)
	return r


func _line(r: NetworkRecord, id: int, a: int, b: int) -> void:
	var l: NetworkLine = NetworkLine.new()
	l.id = id
	l.from_junction = a
	l.to_junction = b
	r.lines.append(l)
	var j: NetworkJunction = r.junction(a)
	j.line_ids.append(id)
	j.breaker_states.append(J.CLOSED)


func _make(strength: float = 400.0) -> NetworkSystem:
	var n: NetworkSystem = NetworkSystem.new()
	n.setup(_record(strength))
	return n


func test_connect_and_disconnect() -> void:
	var n: NetworkSystem = _make()
	var log: Array = []
	n.connection_changed.connect(func(j: int) -> void: log.append(j))
	expect(not n.connection.is_connected_to_network())
	n.request_connect(2)
	expect(n.connection.is_connected_to_network())
	expect_eq(n.connection.junction_id, 2)
	n.request_connect(2)
	n.request_connect(99)
	expect_eq(n.connection.junction_id, 2, "repeat and unknown junctions change nothing")
	n.request_disconnect()
	n.request_disconnect()
	expect(not n.connection.is_connected_to_network())
	expect_eq(log, [2, -1])
	n.free()


func test_connection_to_dead_subnetwork() -> void:
	var n: NetworkSystem = _make()
	n.request_switch(12, false)  # junctions 3-4 lose the source
	n.request_connect(4)
	expect(n.connection.is_connected_to_network(), "a dead subnetwork can still be connected to")
	expect_eq(n.charge_rate(), 0.0)
	n.free()


func test_members_follow_the_subnetwork() -> void:
	var n: NetworkSystem = _make()
	n.request_connect(1)
	expect_eq(Array(n.connection.members(n.graph)), [1, 2, 3, 4])
	n.request_switch(12, false)
	expect_eq(Array(n.connection.members(n.graph)), [1, 2])
	n.free()


func test_charge_rate_is_monotonic_and_clamped() -> void:
	var t: NetworkRuntimeTuning = NetworkRuntimeTuning.new()
	var last: float = 0.0
	for a: float in [1.0, 50.0, 100.0, 200.0, 399.0, 400.0, 800.0, 5000.0]:
		var n: NetworkSystem = _make(a)
		n.tuning = t
		n.request_connect(1)
		var r: float = n.charge_rate()
		expect(r >= last, "monotonic at %s" % a)
		expect(r >= t.generator_charge_rate and r <= t.depot_charge_rate, "clamped at %s" % a)
		last = r
		n.free()
	expect_near(last, t.depot_charge_rate, 0.00001)


func test_no_charge_when_dead_or_unconnected() -> void:
	var n: NetworkSystem = _make()
	expect_eq(n.charge_rate(), 0.0)
	n.request_connect(1)
	expect(n.charge_rate() > 0.0)
	n.request_switch(10, false)  # junction 2 is cut off from the source
	n.request_connect(2)
	expect_eq(n.charge_rate(), 0.0)
	n.free()
	var dead: NetworkSystem = _make(0.0)
	dead.request_connect(1)
	expect_eq(dead.charge_rate(), 0.0, "no source")
	dead.free()


func test_connected_state_replicates_to_a_joining_peer() -> void:
	var host: NetworkSystem = _make()
	host.request_connect(3)
	var client: NetworkSystem = _make()
	var log: Array = []
	client.connection_changed.connect(func(j: int) -> void: log.append(j))
	client.apply_snapshot(host.snapshot())
	expect_eq(client.connection.junction_id, 3)
	expect_eq(client.charge_rate(), host.charge_rate())
	client.apply_snapshot(host.snapshot())
	expect_eq(log, [3], "a repeated snapshot is silent")
	host.request_disconnect()
	client.apply_snapshot(host.snapshot())
	expect(not client.connection.is_connected_to_network())
	host.free()
	client.free()


func test_client_requests_go_to_the_host() -> void:
	var c: NetworkSystem = _make()
	c.simulate_client = true
	var sent: Array = []
	c.request_sender = func(kind: int, id: int, on: bool) -> void: sent.append([kind, id, on])
	c.request_connect(2)
	c.request_disconnect()
	expect_eq(sent.size(), 2)
	expect(not c.connection.is_connected_to_network(), "a client does not simulate")
	c.free()


func test_power_step_adds_network_charge() -> void:
	var n: NetworkSystem = _make()
	n.request_connect(1)
	var rate: float = n.charge_rate()
	var p: PowerSystem = PowerSystem.new()
	p.network_charge_rate = n.charge_rate
	p.charge = 0.5
	p.step(1.0)
	var base: float = p.charge
	var q: PowerSystem = PowerSystem.new()
	q.network_charge_rate = func() -> float: return 0.0
	q.charge = 0.5
	q.step(1.0)
	expect_near(base - q.charge, rate, 0.00001)
	n.request_disconnect()
	var r: PowerSystem = PowerSystem.new()
	r.network_charge_rate = n.charge_rate
	r.charge = 0.5
	r.step(1.0)
	expect_near(r.charge, q.charge, 0.00001, "unconnected adds nothing")
	n.free()
	p.free()
	q.free()
	r.free()
