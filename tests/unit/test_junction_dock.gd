extends TestCase
## JunctionDock: docking mates the hatch and connects the sub to the junction's subnetwork.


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
	r.junction(1).line_ids.append(10)
	r.junction(1).breaker_states.append(NetworkJunction.BreakerState.CLOSED)
	var s: NetworkSource = NetworkSource.new()
	s.id = 1
	s.junction_id = 1
	s.strength = 100.0
	r.sources.append(s)
	return r


func _dock(size: int, net: NetworkSystem, hatch: DorsalHatch) -> JunctionDock:
	net.setup(_record(size))
	var d: JunctionDock = JunctionDock.new()
	d.junction = net.graph._record.junction(2)
	d.network = net
	d.hatch = hatch
	return d


func test_dock_mates_and_connects() -> void:
	for size: int in [NetworkJunction.Size.HUB, NetworkJunction.Size.TRUNK]:
		var net: NetworkSystem = NetworkSystem.new()
		var hatch: DorsalHatch = DorsalHatch.new()
		var d: JunctionDock = _dock(size, net, hatch)
		expect(d.set_docked(true))
		expect(hatch.mated)
		expect_eq(net.connection.junction_id, 2)
		expect_eq(net.connection.subnetwork(net.graph), net.graph.subnetwork_of(1), "on the junction's subnetwork")
		d.free()
		hatch.free()
		net.free()


func test_undock_reverses() -> void:
	var net: NetworkSystem = NetworkSystem.new()
	var hatch: DorsalHatch = DorsalHatch.new()
	var d: JunctionDock = _dock(NetworkJunction.Size.HUB, net, hatch)
	d.set_docked(true)
	expect(d.set_docked(false))
	expect(not hatch.mated)
	expect(not net.connection.is_connected_to_network())
	d.free()
	hatch.free()
	net.free()


func test_field_junction_rejected() -> void:
	var net: NetworkSystem = NetworkSystem.new()
	var hatch: DorsalHatch = DorsalHatch.new()
	var d: JunctionDock = _dock(NetworkJunction.Size.FIELD, net, hatch)
	expect(not d.set_docked(true))
	expect(not hatch.mated)
	expect(not net.connection.is_connected_to_network())
	d.free()
	hatch.free()
	net.free()
