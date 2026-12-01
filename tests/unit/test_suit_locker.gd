extends TestCase
## Suit lockers: take and hang up through the host's decision, replication of the rack
## state, and one suit per peer and per locker.

const SCENE: PackedScene = preload("res://src/interact/suit_locker.tscn")
const INTERIOR: PackedScene = preload("res://src/sub/interior.tscn")

var _made: Array[Node] = []


func after_each() -> void:
	for n: Node in _made:
		if is_instance_valid(n):
			n.free()
	_made.clear()


func _locker(client: bool = false) -> SuitLocker:
	var l: SuitLocker = SCENE.instantiate() as SuitLocker
	l.simulate_client = client
	runner.add_child(l)
	l.set_physics_process(false)
	l.suit.set_physics_process(false)
	_made.append(l)
	return l


## Stands in for the peer's player taking the suit: the suit's holder is the wearer.
func _wear(l: SuitLocker, peer: int) -> void:
	l.suit.state.holder = peer


func test_interior_has_four_lockers_each_with_a_racked_suit() -> void:
	var interior: Node = INTERIOR.instantiate()
	runner.add_child(interior)
	_made.append(interior)
	var lockers: Array[Node] = interior.get_tree().get_nodes_in_group(SuitLocker.GROUP)
	expect_eq(lockers.size(), 4, "four lockers")
	var suits: Dictionary = {}
	var ids: Array[StringName] = SubLayout.suit_lockers()
	for n: Node in lockers:
		var l: SuitLocker = n as SuitLocker
		expect(l.suit != null and l.racked and l.suit.refilling, "racked and refilling")
		suits[l.suit] = true
		expect(ids.has(l.layout_id), "a program id")
		expect(l.position.is_equal_approx(SubLayout.position(l.layout_id)), "at the program position")
	expect_eq(suits.size(), 4, "four distinct suits")


func test_hold_puts_the_suit_on_and_a_second_hangs_it_back() -> void:
	var l: SuitLocker = _locker()
	expect(l.racked and l.suit.refilling, "racked suit refills")
	expect_eq(l.host_toggle(7), SuitLocker.Result.TOOK)
	_wear(l, 7)
	expect(not l.racked, "locker shows empty")
	expect(not l.suit.refilling, "a suit that is out does not refill")
	expect_eq(l.suit.wearer(), 7)
	expect_eq(l.host_toggle(7), SuitLocker.Result.HUNG)
	l.suit.state.holder = InteractableState.NO_HOLDER
	expect(l.racked and l.suit.refilling, "racked again and refilling")


func test_hold_time_gates_the_request() -> void:
	var l: SuitLocker = _locker()
	var p: Array = [0]
	l.player_resolver = func() -> Player:
		p[0] += 1
		return null
	l.begin_interaction()
	l._physics_process(l.hold_sec * 0.5)
	expect_eq(p[0], 0, "a short press asks for nothing")
	expect(l.racked, "still racked")
	l._physics_process(l.hold_sec)
	expect_eq(p[0], 1, "the hold completes once")
	expect(not l.racked, "suit taken")
	l._physics_process(l.hold_sec)
	expect_eq(p[0], 1, "not again until released")


func test_client_sees_the_host_rack_state() -> void:
	var host: SuitLocker = _locker()
	var client: SuitLocker = _locker(true)
	host.host_toggle(7)
	client.apply_snapshot(host.snapshot())
	expect(not client.racked, "client sees it empty")
	expect(not client.suit.refilling, "and its suit out")
	_wear(host, 7)
	host.host_toggle(7)
	client.apply_snapshot(host.snapshot())
	expect(client.racked, "client sees it full again")


func test_two_peers_cannot_take_the_same_suit() -> void:
	var l: SuitLocker = _locker()
	expect_eq(l.host_toggle(7), SuitLocker.Result.TOOK)
	_wear(l, 7)
	expect_eq(l.host_toggle(8), SuitLocker.Result.DENIED, "empty locker gives nothing")
	expect(not l.racked, "unchanged")
	expect_eq(l.suit.wearer(), 7)


func test_a_wearer_cannot_take_a_second_suit() -> void:
	var a: SuitLocker = _locker()
	var b: SuitLocker = _locker()
	a.host_toggle(7)
	_wear(a, 7)
	expect_eq(b.host_toggle(7), SuitLocker.Result.DENIED, "already suited")
	expect(b.racked, "the other suit stays racked")
	expect_eq(b.host_toggle(8), SuitLocker.Result.TOOK, "another peer can")


func test_only_the_wearer_hangs_the_suit() -> void:
	var l: SuitLocker = _locker()
	l.host_toggle(7)
	_wear(l, 7)
	expect_eq(l.host_toggle(8), SuitLocker.Result.DENIED)
	expect(not l.racked)
