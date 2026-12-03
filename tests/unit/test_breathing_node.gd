extends TestCase
## BreathingNode: follows the air supply it breathes from and estimates times to passing out and death.

var _made: Array[Node] = []


func after_each() -> void:
	for n: Node in _made:
		if is_instance_valid(n):
			n.free()
	_made.clear()


func _readouts() -> LifeSupportReadouts:
	var r: LifeSupportReadouts = LifeSupportReadouts.new()
	r.crew_override = 1
	runner.add_child(r)
	r.set_physics_process(false)
	_made.append(r)
	return r


func _node(r: LifeSupportReadouts, client: bool = false) -> BreathingNode:
	var b: BreathingNode = BreathingNode.new()
	b.simulate_client = client
	b.crew_id_override = 1
	b.readouts_override = r
	runner.add_child(b)
	b.set_physics_process(false)
	_made.append(b)
	return b


func _suit() -> DiveSuit:
	var s: DiveSuit = DiveSuit.new()
	runner.add_child(s)
	s.set_physics_process(false)
	_made.append(s)
	return s


func test_estimate_falls_with_o2_and_follows_rate() -> void:
	var r: LifeSupportReadouts = _readouts()
	var b: BreathingNode = _node(r)
	r.o2_level = 0.0
	r.cabin_o2 = 1.0
	b.refresh()
	var first: float = b.seconds_to_passout
	expect(is_finite(first) and first > 0.0)
	r.cabin_o2 = 0.5
	b.refresh()
	expect(b.seconds_to_passout < first)
	var one: float = b.seconds_to_passout
	r.crew_override = 2
	b.refresh()
	expect_near(b.seconds_to_passout, one / 2.0, 0.001, "double draw, half the time")
	expect_near(b.seconds_to_death, b.params.cabin_passout_o2 / 2.0, 0.001)


func test_death_time_counts_from_passing_out() -> void:
	var r: LifeSupportReadouts = _readouts()
	var b: BreathingNode = _node(r)
	r.o2_level = 0.0
	r.cabin_o2 = 0.05
	b.refresh()
	expect_near(b.seconds_to_passout, 0.0)
	expect_near(b.seconds_to_death, 60.0, 0.01, "60 breather-seconds left above death")


func test_infinite_when_net_rate_not_positive() -> void:
	var r: LifeSupportReadouts = _readouts()
	var b: BreathingNode = _node(r)
	r.crew_override = 0
	b.refresh()
	expect(is_inf(b.seconds_to_passout))
	expect(is_inf(b.seconds_to_death))
	var s: SuitAirSupply = SuitAirSupply.new(DiveSuitModel.new(), b.params)
	s.suit.params.drain_rate = -1.0
	s.suit.set_worn(true)
	b.supply = s
	b.recompute()
	expect(is_inf(b.seconds_to_passout))
	expect(is_inf(b.seconds_to_death))


func test_attaches_to_suit_then_cabin() -> void:
	var r: LifeSupportReadouts = _readouts()
	var b: BreathingNode = _node(r)
	var suit: DiveSuit = _suit()
	b.refresh()
	expect_eq(b.supply_kind, &"cabin")
	suit.state.holder = 1
	suit.model.set_worn(true)
	b.refresh()
	expect_eq(b.supply_kind, &"suit")
	expect_near(b.seconds_to_passout, suit.model.air / suit.model.params.drain_rate, 0.001)
	suit.model.air = 0.0
	b.refresh()
	expect_eq(b.supply_kind, &"cabin")
	suit.model.air = 100.0
	b.refresh()
	expect_eq(b.supply_kind, &"suit")
	suit.state.holder = InteractableState.NO_HOLDER
	suit.model.set_worn(false)
	b.refresh()
	expect_eq(b.supply_kind, &"cabin")
	suit.state.holder = 2
	suit.model.set_worn(true)
	b.refresh()
	expect_eq(b.supply_kind, &"cabin", "someone else's suit")


func test_cabin_net_rate_includes_survivors() -> void:
	var r: LifeSupportReadouts = _readouts()
	var sv: SurvivorsAboard = SurvivorsAboard.new()
	runner.add_child(sv)
	_made.append(sv)
	var supply: CabinAirSupply = CabinAirSupply.new(r, BreathingParams.new())
	expect_near(supply.net_rate(), 1.0)
	sv.count = 3
	expect_near(supply.net_rate(), 4.0)


func test_estimate_replicates() -> void:
	var r: LifeSupportReadouts = _readouts()
	var host: BreathingNode = _node(r)
	var client: BreathingNode = _node(r, true)
	r.cabin_o2 = 0.6
	host.refresh()
	client.apply_snapshot(host.snapshot())
	expect_near(client.seconds_to_passout, host.seconds_to_passout)
	expect_near(client.seconds_to_death, host.seconds_to_death)
	expect_eq(client.supply_kind, &"cabin")
	r.crew_override = 0
	host.refresh()
	client.apply_snapshot(host.snapshot())
	expect(is_inf(client.seconds_to_passout), "infinity survives")
	# A joining peer gets the full snapshot: every field is in it.
	var snap: Dictionary = host.snapshot()
	expect(snap.has("passout") and snap.has("death") and snap.has("kind"))
	client.set_physics_process(true)
	client._physics_process(1.0)
	expect(is_inf(client.seconds_to_passout), "a client never recomputes")
