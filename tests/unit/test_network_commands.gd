extends TestCase
## NetworkCommands: availability, host validation and the request sender seam.
## Junctions 1-2 (live: source at 1) and 3-4 (dead) are separate subnetworks. Site 7 sits on 2, site 8 on 3.

const A := NetworkCommands.Availability
const ON: StringName = &"call_on"

var _operators: Array[int] = [2]


func _record() -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2, 3, 4]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		r.junctions.append(j)
	_line(r, 10, 1, 2)
	_line(r, 11, 3, 4)
	var s: NetworkSource = NetworkSource.new()
	s.id = 1
	s.junction_id = 1
	s.strength = 100.0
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
	j.breaker_states.append(NetworkJunction.BreakerState.CLOSED)


## Returns [net, commands, calls]; a fake site 7 registers `call_on` and records handler calls in [calls].
func _make() -> Array:
	var n: NetworkSystem = NetworkSystem.new()
	n.setup(_record())
	n.attach_site(7, 2)
	n.attach_site(8, 3)
	var c: NetworkCommands = NetworkCommands.new()
	c.bind(n)
	c.operator_check = func(peer: int) -> bool: return _operators.has(peer)
	var calls: Array = []
	var cmds: Array[Dictionary] = [{"id": ON, "label": "CALL ON"}]
	c.register_site(7, cmds, func(id: StringName) -> void: calls.append(id))
	c.register_site(8, cmds, func(id: StringName) -> void: calls.append(id))
	return [n, c, calls]


func _free(t: Array) -> void:
	(t[0] as Node).free()
	(t[1] as Node).free()


func test_availability_results() -> void:
	var t: Array = _make()
	var n: NetworkSystem = t[0]
	var c: NetworkCommands = t[1]
	expect_eq(c.availability(7), A.NOT_CONNECTED)
	n.request_connect(1)
	expect_eq(c.availability(7), A.OK)
	expect_eq(c.availability(8), A.OTHER_SUBNETWORK)
	n.request_disconnect()
	n.request_connect(3)
	expect_eq(c.availability(8), A.NO_POWER)
	expect_eq(NetworkCommands.availability_text(A.NOT_CONNECTED), "NOT CONNECTED")
	expect_eq(NetworkCommands.availability_text(A.OTHER_SUBNETWORK), "OTHER SUBNETWORK")
	expect_eq(NetworkCommands.availability_text(A.NO_POWER), "NO POWER")
	expect_eq(NetworkCommands.availability_text(A.OK), "OK")
	_free(t)


func test_non_operator_refused_valid_runs_once() -> void:
	var t: Array = _make()
	var n: NetworkSystem = t[0]
	var c: NetworkCommands = t[1]
	var calls: Array = t[2]
	n.request_connect(1)
	expect(not c.host_request(3, 7, ON), "a non-operator is refused")
	expect_eq(calls.size(), 0)
	expect(c.host_request(2, 7, ON))
	expect_eq(calls.size(), 1, "the handler ran exactly once")
	expect_eq(calls[0], ON)
	_free(t)


func test_unavailable_or_unknown_is_refused() -> void:
	var t: Array = _make()
	var n: NetworkSystem = t[0]
	var c: NetworkCommands = t[1]
	var calls: Array = t[2]
	expect(not c.host_request(2, 7, ON), "not connected")
	n.request_connect(1)
	expect(not c.host_request(2, 8, ON), "other subnetwork")
	expect(not c.host_request(2, 7, &"nope"), "unknown command")
	expect(not c.host_request(2, 99, ON), "unknown site")
	expect_eq(calls.size(), 0)
	_free(t)


func test_client_requests_go_through_the_sender_to_the_host() -> void:
	var t: Array = _make()
	var n: NetworkSystem = t[0]
	var host: NetworkCommands = t[1]
	var calls: Array = t[2]
	n.request_connect(1)
	var client: NetworkCommands = NetworkCommands.new()
	client.simulate_client = true
	var sent: Array = []
	client.request_sender = func(site: Variant, cmd: StringName) -> void:
		sent.append([site, cmd])
		host.host_request(2, site, cmd)
	client.request_command(7, ON)
	expect_eq(sent.size(), 1)
	expect_eq(sent[0], [7, ON])
	expect_eq(calls.size(), 1, "the host applied it")
	expect(not client.host_request(2, 7, ON), "a client never applies a request itself")
	expect_eq(calls.size(), 1)
	client.free()
	_free(t)
