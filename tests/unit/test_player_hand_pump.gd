extends TestCase
## Player: E on an aimed HandPump grabs it, E release lets go, the left mouse does not grab it.

const PLAYER_SCENE: PackedScene = preload("res://src/player/player.tscn")

var _made: Array[Node] = []


func after_each() -> void:
	for n: Node in _made:
		if is_instance_valid(n):
			n.free()
	_made.clear()


func _player() -> Player:
	var p: Player = PLAYER_SCENE.instantiate() as Player
	p.name = "1"
	runner.add_child(p)
	_made.append(p)
	p.set_physics_process(false)
	p.set_process(false)
	return p


func _pump() -> HandPump:
	var h: HandPump = HandPump.new()
	runner.add_child(h)
	_made.append(h)
	return h


func test_activate_grabs_and_release_lets_go() -> void:
	var p: Player = _player()
	var h: HandPump = _pump()
	p.activate_on(h)
	expect(p.held_control() == h, "held on E")
	p.release_activate()
	expect(p.held_control() == null, "let go on E release")


func test_left_mouse_does_not_grab_pump() -> void:
	var p: Player = _player()
	var h: HandPump = _pump()
	p.press_interact(h)
	expect(p.held_control() == null, "click does not grab")


func test_left_mouse_still_grabs_other_controls() -> void:
	var p: Player = _player()
	var c: Interactable = Interactable.new()
	runner.add_child(c)
	_made.append(c)
	p.press_interact(c)
	expect(p.held_control() == c)


func test_activate_on_seat_still_sits() -> void:
	var p: Player = _player()
	var s: StationSeat = StationSeat.new()
	runner.add_child(s)
	_made.append(s)
	p.activate_on(s)
	expect(p.is_seated(), "seated")
	p.activate_on(null)
	expect(not p.is_seated(), "E stands up again")


func test_activate_on_wearable_still_puts_on() -> void:
	var p: Player = _player()
	var w: Wearable = Wearable.new()
	runner.add_child(w)
	_made.append(w)
	p.activate_on(w)
	expect(p.worn() == w)
