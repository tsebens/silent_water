extends TestCase
## NetworkGraph: subnetworks, amperage, dead subnetworks and membership, from a fixture record.

const PRESET: String = "res://src/network/presets/network_runtime_tuning.tres"


## Junctions 1-2-3 in a chain (lines 10: 1->2, 11: 2->3); junction 4 apart. Source 100 at 1, 50 at 3.
func _record() -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2, 3, 4]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		r.junctions.append(j)
	_line(r, 10, 1, 2)
	_line(r, 11, 2, 3)
	var s1: NetworkSource = NetworkSource.new()
	s1.id = 1
	s1.junction_id = 1
	s1.strength = 100.0
	r.sources.append(s1)
	var s2: NetworkSource = NetworkSource.new()
	s2.id = 2
	s2.junction_id = 3
	s2.strength = 50.0
	r.sources.append(s2)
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


func test_two_lines_join_at_a_junction() -> void:
	var g: NetworkGraph = NetworkGraph.new(_record())
	expect(g.same_subnetwork(1, 3))
	expect_eq(g.subnetwork_count(), 2)
	expect(not g.same_subnetwork(1, 4))


func test_breaker_off_splits() -> void:
	var g: NetworkGraph = NetworkGraph.new(_record())
	g.set_breaker_on(11, false)
	expect(not g.same_subnetwork(2, 3))
	expect(g.same_subnetwork(1, 2))
	g.set_breaker_on(11, true)
	expect(g.same_subnetwork(1, 3))


func test_breaker_tripped_and_blown_split() -> void:
	for state: int in [NetworkJunction.BreakerState.TRIPPED, NetworkJunction.BreakerState.BLOWN]:
		var g: NetworkGraph = NetworkGraph.new(_record())
		g.set_breaker_state(10, state)
		expect(not g.same_subnetwork(1, 2), "state %d splits" % state)
		expect(g.same_subnetwork(2, 3))
		g.set_breaker_state(10, NetworkJunction.BreakerState.CLOSED)
		expect(g.same_subnetwork(1, 2))


func test_broken_line_splits_and_splice_rejoins() -> void:
	var r: NetworkRecord = _record()
	r.line(10).break_at_m = 5.0
	var g: NetworkGraph = NetworkGraph.new(r)
	expect(not g.same_subnetwork(1, 2))
	g.set_line_broken(10, false)
	expect(g.same_subnetwork(1, 3))
	expect(r.line(10).has_break(), "record is read-only")


func test_amperage_is_sum_of_sources() -> void:
	var g: NetworkGraph = NetworkGraph.new(_record())
	expect_near(g.amperage(g.subnetwork_of(2)), 150.0)
	g.set_breaker_on(11, false)
	expect_near(g.junction_power(1), 100.0)
	expect_near(g.junction_power(3), 50.0)


func test_sourceless_subnetwork_is_dead() -> void:
	var g: NetworkGraph = NetworkGraph.new(_record())
	expect(g.is_dead(g.subnetwork_of(4)))
	expect(not g.is_dead(g.subnetwork_of(1)))
	expect_eq(g.dead_subnetworks().size(), 1)
	g.set_breaker_on(10, false)
	g.set_breaker_on(11, false)
	expect_eq(g.dead_subnetworks().size(), 2, "junctions 2 and 4 are lone and sourceless")
	expect_near(g.junction_power(2), 0.0)


func test_membership_queries() -> void:
	var g: NetworkGraph = NetworkGraph.new(_record())
	var m: PackedInt32Array = g.members(g.subnetwork_of(1))
	expect_eq(m.size(), 3)
	expect(m.has(2))
	expect_eq(g.subnetwork_of(99), -1)
	expect(not g.same_subnetwork(99, 99))
	expect_eq(g.members(-1).size(), 0)


func test_site_power_through_attached_junction() -> void:
	var g: NetworkGraph = NetworkGraph.new(_record())
	g.attach_site(500, 2)
	g.attach_site(501, 4)
	expect_near(g.site_power(500), 150.0)
	expect_near(g.site_power(501), 0.0)
	expect_near(g.site_power(999), 0.0)


func test_changed_signal_fires() -> void:
	var g: NetworkGraph = NetworkGraph.new(_record())
	var n: Array[int] = [0]
	g.changed.connect(func() -> void: n[0] += 1)
	g.set_breaker_on(10, false)
	expect_eq(n[0], 1)


func test_runtime_tuning_preset() -> void:
	var t: NetworkRuntimeTuning = load(PRESET) as NetworkRuntimeTuning
	expect(t != null)
	expect(t.is_valid())
	expect_near(t.charge_rate(0.0), 0.0)
	expect_near(t.charge_rate(1.0), t.generator_charge_rate, 0.0005)
	expect_near(t.charge_rate(10000.0), t.depot_charge_rate)
	var mid: float = t.charge_rate(200.0)
	expect(mid > t.generator_charge_rate and mid < t.depot_charge_rate)
