extends TestCase
## A racked suit refills from the sub's O2 tank: the tank pays for the air gained.

const SUIT: PackedScene = preload("res://src/interact/suit_locker.tscn")

var _made: Array[Node] = []


func after_each() -> void:
	for n: Node in _made:
		if is_instance_valid(n):
			n.free()
	_made.clear()


func _ls(o2: float) -> LifeSupportReadouts:
	var ls: LifeSupportReadouts = LifeSupportReadouts.new()
	runner.add_child(ls)
	ls.set_physics_process(false)
	ls.o2_level = o2
	_made.append(ls)
	return ls


func _suit(air: float, refilling: bool = true) -> DiveSuit:
	var l: SuitLocker = SUIT.instantiate() as SuitLocker
	runner.add_child(l)
	l.set_physics_process(false)
	_made.append(l)
	var s: DiveSuit = l.suit
	s.set_physics_process(false)
	s.refilling = refilling
	s.model.air = air
	return s


func _step(s: DiveSuit, dt: float) -> void:
	s.model.set_worn(s.state.holder != InteractableState.NO_HOLDER)
	s.model.step(dt, false)
	if s.refilling and not s.model.worn:
		s._refill_from_tank(dt)


func test_racked_suit_gains_air_and_tank_falls_by_converted_amount() -> void:
	var ls: LifeSupportReadouts = _ls(1.0)
	var s: DiveSuit = _suit(100.0)
	var p: DiveSuitParams = s.model.params
	_step(s, 2.0)
	var gained: float = 2.0 * p.refill_rate
	expect_near(s.model.air, 100.0 + gained, 0.001, "air gained at the tuned rate")
	expect_near(ls.o2_level, 1.0 - gained * p.o2_tank_per_air_second, 0.00001, "tank paid")


func test_worn_out_or_full_suit_draws_nothing() -> void:
	var ls: LifeSupportReadouts = _ls(1.0)
	var worn: DiveSuit = _suit(100.0)
	worn.state.holder = 5
	_step(worn, 1.0)
	var out: DiveSuit = _suit(100.0, false)
	_step(out, 1.0)
	var full: DiveSuit = _suit(out.model.params.air_capacity_seconds)
	_step(full, 1.0)
	expect_eq(ls.o2_level, 1.0, "no draw")
	expect(out.model.air == 100.0, "an out suit does not refill")


func test_empty_tank_refills_nothing_and_never_goes_negative() -> void:
	var ls: LifeSupportReadouts = _ls(0.0)
	var s: DiveSuit = _suit(100.0)
	_step(s, 1.0)
	expect_eq(s.model.air, 100.0, "no refill")
	expect_eq(ls.o2_level, 0.0, "tank stays at zero")


func test_a_nearly_empty_tank_gives_only_what_it_has() -> void:
	var ls: LifeSupportReadouts = _ls(0.0)
	var s: DiveSuit = _suit(100.0)
	var rate: float = s.model.params.o2_tank_per_air_second
	ls.o2_level = 5.0 * rate
	_step(s, 10.0)
	expect_near(s.model.air, 105.0, 0.001, "five seconds of air")
	expect_eq(ls.o2_level, 0.0, "tank drained")


func test_the_o2_readout_falls_while_a_suit_refills() -> void:
	var ls: LifeSupportReadouts = _ls(1.0)
	var s: DiveSuit = _suit(0.0)
	var before: float = ls.readout(&"o2_level")
	_step(s, 1.0)
	expect(ls.readout(&"o2_level") < before, "readout fell")
