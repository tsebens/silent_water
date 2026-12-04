extends TestCase
## ZoneAir and ZoneAirSupply: facility zone O2 and the breathing node's third supply.

var _made: Array[Node] = []


func after_each() -> void:
	for n: Node in _made:
		if is_instance_valid(n):
			n.free()
	_made.clear()


func _air() -> ZoneAir:
	var t: ZoneAirTuning = ZoneAirTuning.new()
	t.zone_o2_capacity = 100.0
	t.refill_per_second = 10.0
	t.gas_per_o2 = 0.1
	var a: ZoneAir = ZoneAir.create(["a", "b"], t)
	return a


func _node(a: ZoneAir) -> BreathingNode:
	var b: BreathingNode = BreathingNode.new()
	b.crew_id_override = 1
	b.zone_air = a
	runner.add_child(b)
	b.set_physics_process(false)
	_made.append(b)
	return b


func test_o2_falls_with_occupants_and_refills() -> void:
	var a: ZoneAir = _air()
	a.place(1, &"a")
	a.place(2, &"a")
	var store: FacilityGasStore = FacilityGasStore.create(50.0)
	expect_eq(a.net_rate(&"a"), 2.0)
	a.step(1.0, null, null)
	expect_eq(a.o2_of(&"a"), 98.0)
	expect_eq(a.o2_of(&"b"), 100.0)
	a.step(1.0, null, store)
	expect(a.o2_of(&"a") > 96.0)
	expect(store.amount < 50.0)
	a.place(1, &"")
	a.place(2, &"")
	a.step(1.0, null, store)
	expect_eq(a.o2_of(&"a"), 100.0)


func test_net_rate_is_draw_minus_production() -> void:
	var a: ZoneAir = _air()
	a.place(1, &"a")
	a.production["a"] = 0.25
	expect_eq(a.net_rate(&"a"), 0.75)
	a.production["a"] = 3.0
	expect(a.net_rate(&"a") < 0.0)


func test_node_uses_zone_supply_and_reattaches() -> void:
	var a: ZoneAir = _air()
	var b: BreathingNode = _node(a)
	b.readouts_override = null
	b.refresh()
	expect(b.supply == null)
	a.place(1, &"a")
	b.refresh()
	expect_eq(b.supply_kind, &"zone")
	expect((b.supply as ZoneAirSupply).zone == &"a")
	a.place(1, &"b")
	b.refresh()
	expect((b.supply as ZoneAirSupply).zone == &"b")
	a.place(1, &"")
	b.refresh()
	expect(b.supply == null)
	a.place(1, &"a")
	var s: DiveSuit = DiveSuit.new()
	runner.add_child(s)
	s.set_physics_process(false)
	_made.append(s)
	s.state.holder = 1
	s.model.set_worn(true)
	b.refresh()
	expect_eq(b.supply_kind, &"suit")
	s.model.air = 0.0
	b.refresh()
	expect_eq(b.supply_kind, &"zone")


func test_round_trip() -> void:
	var a: ZoneAir = _air()
	a.place(1, &"a")
	a.production["b"] = 2.0
	a.step(1.0, null, null)
	var c: ZoneAir = ZoneAir.from_dict(a.to_dict())
	expect_eq(c.o2_of(&"a"), a.o2_of(&"a"))
	expect(c.zone_of_person(1) == &"a")
	expect_eq(c.production["b"], 2.0)
