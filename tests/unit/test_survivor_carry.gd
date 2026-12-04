extends TestCase
## Carrying: pickup and put-down rules, the carrier's speed factor, replication,
## and dropping when the carrier leaves.

const PLAYER_SCENE: PackedScene = preload("res://src/player/player.tscn")

var s: Survivor
var _made: Array[Node] = []


func before_each() -> void:
	s = Survivor.new()
	runner.add_child(s)


func after_each() -> void:
	s.free()
	for n: Node in _made:
		if is_instance_valid(n):
			n.free()
	_made.clear()


func _player(id: String) -> Player:
	var p: Player = PLAYER_SCENE.instantiate() as Player
	p.name = id
	runner.add_child(p)
	_made.append(p)
	p.set_physics_process(false)
	p.set_process(false)
	return p


func test_conscious_survivor_cannot_be_carried() -> void:
	s.toggle_carry(1)
	expect(not s.carry.is_carried())


func test_unconscious_survivor_pick_up_and_put_down() -> void:
	s.condition.state = SurvivorState.State.UNCONSCIOUS
	s.toggle_carry(1)
	expect_eq(s.carry.carrier_id, 1)
	s.toggle_carry(1)
	expect(not s.carry.is_carried())


func test_body_pick_up_and_put_down() -> void:
	s.condition.state = SurvivorState.State.DEAD
	s.toggle_carry(2)
	expect_eq(s.carry.carrier_id, 2)
	s.toggle_carry(2)
	expect(not s.carry.is_carried())


func test_only_one_carrier() -> void:
	s.condition.state = SurvivorState.State.UNCONSCIOUS
	s.toggle_carry(1)
	s.toggle_carry(2)
	expect_eq(s.carry.carrier_id, 1)


func test_pick_up_stops_following() -> void:
	s.toggle(1)
	s.condition.state = SurvivorState.State.UNCONSCIOUS
	s.toggle_carry(1)
	expect_eq(s.mode, Survivor.Mode.WAIT)


func test_speed_factor_while_carrying_and_restored() -> void:
	var p: Player = _player("5")
	expect_near(p.carry_speed_multiplier(), 1.0)
	s.condition.state = SurvivorState.State.UNCONSCIOUS
	s.toggle_carry(5)
	expect_near(p.carry_speed_multiplier(), s.carry_tuning.speed_factor)
	expect(s.carry_tuning.speed_factor < 1.0)
	s.toggle_carry(5)
	expect_near(p.carry_speed_multiplier(), 1.0)


func test_other_player_not_slowed() -> void:
	var other: Player = _player("6")
	s.condition.state = SurvivorState.State.DEAD
	s.toggle_carry(5)
	expect_near(other.carry_speed_multiplier(), 1.0)


func test_carried_survivor_rides_with_carrier() -> void:
	var p: Player = _player("5")
	s.condition.state = SurvivorState.State.UNCONSCIOUS
	s.toggle_carry(5)
	p.global_position = Vector3(4.0, 0.0, 3.0)
	s.tick_carry()
	expect_near(s.global_position.x, 4.0, 1.0)
	expect_near(s.global_position.z, 3.0, 1.0)


func test_carrier_leaving_drops_survivor() -> void:
	var p: Player = _player("5")
	s.condition.state = SurvivorState.State.UNCONSCIOUS
	s.toggle_carry(5)
	p.free()
	_made.clear()
	s.tick_carry()
	expect(not s.carry.is_carried())


func test_peer_left_drops_survivor() -> void:
	s.condition.state = SurvivorState.State.DEAD
	s.toggle_carry(9)
	s._on_carrier_peer_left(8)
	expect(s.carry.is_carried())
	s._on_carrier_peer_left(9)
	expect(not s.carry.is_carried())


func test_carry_replicates() -> void:
	s.condition.state = SurvivorState.State.UNCONSCIOUS
	s.toggle_carry(3)
	var c: Survivor = Survivor.new()
	c.simulate_client = true
	runner.add_child(c)
	c.apply_snapshot(s.snapshot())
	expect_eq(c.carry.carrier_id, 3)
	expect_eq(int(c.condition.state), int(SurvivorState.State.UNCONSCIOUS))
	# A client cannot change who carries.
	c.toggle_carry(4)
	expect_eq(c.carry.carrier_id, 3)
	c.free()
