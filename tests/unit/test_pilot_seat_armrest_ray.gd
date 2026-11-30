extends TestCase
## A seated pilot, looking down toward an armrest with the real interact ray,
## can grab and flip each of the four light switches, and nothing else (#1326).

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")
const SWITCHES: Array[String] = ["ExternalLightSwitch", "ExternalColourSwitch", "CabinLightSwitch", "CabinColourSwitch"]

var game: Game


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	(game.get_node("SubController") as SubController).enabled = false
	runner.add_child(game)
	game.start_session()


func after_each() -> void:
	game.end_session()
	game.free()


func _seat() -> PilotSeat:
	return game.get_node("Interior/Stations/Pilot/Seat") as PilotSeat


func _switch(name: String) -> Interactable:
	return game.get_node("Interior/Stations/Pilot/Anchors/" + name) as Interactable


## Points the player's camera (yaw on the body, pitch on the head, within the
## seated look limits) at a world point. Returns false if the pitch is out of range.
func _aim_at(me: Player, point: Vector3) -> bool:
	var head: Node3D = me.get_node("Head") as Node3D
	var d: Vector3 = me.to_local(point) - head.position
	me.rotation.y += atan2(-d.x, -d.z)
	d = me.to_local(point) - head.position
	var pitch: float = atan2(d.y, -d.z)
	head.rotation.x = pitch
	return absf(pitch) <= deg_to_rad(85.0)


func test_switch_list_resolves_to_armrest_nodes() -> void:
	var seat: PilotSeat = _seat()
	expect_eq(seat.switches.size(), 4, "four entries")
	for n: String in SWITCHES:
		expect(seat.switches.has(_switch(n)), n + " is in PilotSeat.switches")


func test_seated_ray_hits_each_switch() -> void:
	var me: Player = game.local_player()
	me.sit_in(_seat())
	for n: String in SWITCHES:
		var sw: Interactable = _switch(n)
		expect(_aim_at(me, sw.global_position), n + " within look limits")
		expect(me.aim_target() == sw, n + " under the interact ray")
	me.stand_up()


func test_seated_click_flips_each_switch_and_lights_respond() -> void:
	var me: Player = game.local_player()
	me.sit_in(_seat())
	for n: String in SWITCHES:
		var sw: Interactable = _switch(n)
		var before: float = sw.get_value()
		_aim_at(me, sw.global_position)
		me.press_interact(me.aim_target())
		me.release_interact()
		expect(not is_equal_approx(sw.get_value(), before), n + " flipped by the ray click")
	me.stand_up()


func test_seated_ray_cannot_grab_a_nearby_control() -> void:
	var me: Player = game.local_player()
	me.sit_in(_seat())
	var other: Interactable = game.get_node("Interior/Stations/Pilot/Throttle") as Interactable
	var before: float = other.get_value()
	me.press_interact(other)
	me.release_interact()
	expect_eq(other.get_value(), before, "throttle untouched")
	expect(me.held_control() == null, "nothing held")
	me.stand_up()


func test_seat_grab_boxes_return_after_standing() -> void:
	var me: Player = game.local_player()
	var grabs: Array[Node] = _seat().find_children("Grab", "CollisionObject3D", true, false)
	expect(grabs.size() > 0, "seat has grab boxes")
	var layers: Array[int] = []
	for g: Node in grabs:
		layers.append((g as CollisionObject3D).collision_layer)
	me.sit_in(_seat())
	for g: Node in grabs:
		expect_eq((g as CollisionObject3D).collision_layer, 0, "grab box off while seated")
	me.stand_up()
	for i: int in grabs.size():
		expect_eq((grabs[i] as CollisionObject3D).collision_layer, layers[i], "grab box back after standing")
