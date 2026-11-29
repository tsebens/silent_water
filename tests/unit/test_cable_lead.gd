extends TestCase
## CableLead and LeadSocket: plugging in at a field junction, unplugging, the lead's reach, and host authority.


func _record(size: int) -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		j.size = size as NetworkJunction.Size
		r.junctions.append(j)
	var l: NetworkLine = NetworkLine.new()
	l.id = 10
	l.from_junction = 1
	l.to_junction = 2
	r.lines.append(l)
	var s: NetworkSource = NetworkSource.new()
	s.id = 1
	s.junction_id = 1
	s.strength = 100.0
	r.sources.append(s)
	return r


func _net(size: int) -> NetworkSystem:
	var net: NetworkSystem = NetworkSystem.new()
	net.setup(_record(size))
	return net


func _socket(net: NetworkSystem, at: Vector3 = Vector3.ZERO) -> LeadSocket:
	var s: LeadSocket = LeadSocket.new()
	s.junction = net.graph._record.junction(2)
	s.position = at
	return s


func _lead(net: NetworkSystem) -> CableLead:
	var l: CableLead = CableLead.new()
	l.network = net
	return l


func test_plug_connects_and_unplug_disconnects() -> void:
	var net: NetworkSystem = _net(NetworkJunction.Size.FIELD)
	var sock: LeadSocket = _socket(net)
	var lead: CableLead = _lead(net)
	expect(lead.plug_into(sock))
	expect(lead.is_plugged())
	expect_eq(net.connection.junction_id, 2)
	expect(lead.unplug())
	expect(not lead.is_plugged())
	expect(not net.connection.is_connected_to_network())
	expect(not lead.unplug(), "nothing to unplug")
	lead.free()
	sock.free()
	net.free()


func test_sub_beyond_lead_disconnects_within_stays() -> void:
	var net: NetworkSystem = _net(NetworkJunction.Size.FIELD)
	var sock: LeadSocket = _socket(net)
	var lead: CableLead = _lead(net)
	var reach: float = net.tuning.lead_length_m
	lead.plug_into(sock)
	lead.position = Vector3(reach - 0.5, 0.0, 0.0)
	expect(lead.check_reach(), "within the length stays connected")
	expect(net.connection.is_connected_to_network())
	lead.position = Vector3(reach + 0.5, 0.0, 0.0)
	expect(not lead.check_reach())
	expect(not lead.is_plugged())
	expect(not net.connection.is_connected_to_network())
	lead.free()
	sock.free()
	net.free()


func test_cannot_plug_from_beyond_reach() -> void:
	var net: NetworkSystem = _net(NetworkJunction.Size.FIELD)
	var sock: LeadSocket = _socket(net, Vector3(net.tuning.lead_length_m + 1.0, 0.0, 0.0))
	var lead: CableLead = _lead(net)
	expect(not lead.plug_into(sock))
	expect(not net.connection.is_connected_to_network())
	lead.free()
	sock.free()
	net.free()


func test_plug_request_is_replicated_and_host_decides() -> void:
	var client: NetworkSystem = _net(NetworkJunction.Size.FIELD)
	client.simulate_client = true
	var sent: Array = []
	client.request_sender = func(kind: int, id: int, on: bool) -> void: sent.append([kind, id, on])
	var sock: LeadSocket = _socket(client)
	var lead: CableLead = _lead(client)
	lead.plug_into(sock)
	expect_eq(sent.size(), 1)
	expect_eq(sent[0][1], 2, "asks the host to plug into junction 2")
	expect(not client.connection.is_connected_to_network(), "the client does not decide")
	var host: NetworkSystem = _net(NetworkJunction.Size.FIELD)
	host._rpc_request(sent[0][0], sent[0][1], sent[0][2])
	expect_eq(host.connection.junction_id, 2)
	client.apply_snapshot(host.snapshot())
	expect_eq(client.connection.junction_id, 2, "the host's decision reaches the client")
	lead.free()
	sock.free()
	client.free()
	host.free()


func test_hub_and_trunk_sockets_rejected() -> void:
	for size: int in [NetworkJunction.Size.HUB, NetworkJunction.Size.TRUNK]:
		var net: NetworkSystem = _net(size)
		var sock: LeadSocket = _socket(net)
		var lead: CableLead = _lead(net)
		expect(not sock.accepts_lead())
		expect(not lead.plug_into(sock))
		net.request_plug(2)
		expect(not net.connection.is_connected_to_network(), "the host rejects it too")
		lead.free()
		sock.free()
		net.free()
