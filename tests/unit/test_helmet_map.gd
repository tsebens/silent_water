extends TestCase
## Helmet map: a HoloMap centred on the diver, consistent with the pilot's map,
## hidden with the helmet display, and independent of the DISPLAYS circuit.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var game: Game


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	game.start_session()
	(game.get_node("World/Apex") as ApexMonster).set_active(false)


func after_each() -> void:
	game.end_session()
	game.free()


func _frames(n: int) -> void:
	for i: int in range(n):
		await runner.get_tree().process_frame


## A helmet map whose diver stands at [param local] in the sub.
func _helmet(local: Vector3) -> HelmetMap:
	var diver: Node3D = Node3D.new()
	diver.position = local
	runner.add_child(diver)
	var hm: HelmetMap = HelmetMap.new()
	hm.player_path = ^".."
	diver.add_child(hm)
	return hm


func test_diver_at_centre_and_sub_at_offset() -> void:
	game.sub_frame.set_pose(Transform3D(Basis(), Vector3(100, -80, -300)))
	var local: Vector3 = Vector3(2, 0, 3)
	var hm: HelmetMap = _helmet(local)
	await _frames(3)
	var h: HoloMap = hm.holo
	var diver_w: Vector3 = game.sub_frame.sub_to_world(local)
	expect(hm.diver_world().is_equal_approx(diver_w), "diver world position")
	var c: Vector3 = h.to_display(diver_w)
	expect_near(c.x, 0.0, 1e-4, "diver x at centre")
	expect_near(c.z, 0.0, 1e-4, "diver z at centre")
	var sub: Vector3 = h.to_display(game.sub_frame.sub_transform.origin)
	var off: Vector3 = (game.sub_frame.sub_transform.origin - diver_w) / h.meters_per_unit
	expect_near(sub.x, off.x, 1e-3, "sub x offset")
	expect_near(sub.z, off.z, 1e-3, "sub z offset")
	hm.get_parent().queue_free()


func test_objective_and_pin_offsets_match_pilot_map() -> void:
	var pilot: HoloMap = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	var hm: HelmetMap = _helmet(Vector3.ZERO)
	hm.heading_up = false
	await _frames(3)
	var h: HoloMap = hm.holo
	h.heading_up = false
	pilot.heading_up = false
	await _frames(2)
	var target: Node3D = game.get_node("World/ScanTarget") as Node3D
	var a: Vector3 = target.position
	var b: Vector3 = game.sub_frame.sub_transform.origin + Vector3(40, -5, -90)
	# Relative offset in world metres, scaled by each map's own zoom, agrees.
	var dh: Vector3 = (h.to_display(a) - h.to_display(b)) * h.meters_per_unit
	var dp: Vector3 = (pilot.to_display(a) - pilot.to_display(b)) * pilot.meters_per_unit
	expect_near(dh.x, dp.x, 0.05, "x offsets agree")
	expect_near(dh.z, dp.z, 0.05, "z offsets agree")
	hm.get_parent().queue_free()


func test_follow_and_focus_unchanged() -> void:
	var pilot: HoloMap = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	var sub: Vector3 = game.sub_frame.sub_transform.origin
	expect(not pilot.follow_world.is_valid(), "no follower by default")
	expect(pilot.view_center(sub).is_equal_approx(sub), "follows the sub")
	pilot.follow_sub = false
	pilot.focus = Vector3(5, -6, 7)
	expect(pilot.view_center(sub).is_equal_approx(Vector3(5, -6, 7)), "uses focus")
	expect(pilot.uses_display_power, "pilot map uses DISPLAYS")


func test_hidden_with_display_and_not_on_displays_power() -> void:
	var disp: Node3D = Node3D.new()
	runner.add_child(disp)
	var hm: HelmetMap = HelmetMap.new()
	disp.add_child(hm)
	await _frames(2)
	disp.visible = false
	expect(not hm.is_visible_in_tree(), "hidden with the display")
	disp.visible = true
	expect(hm.is_visible_in_tree(), "shown with the display")
	var power: PowerSystem = runner.get_tree().get_first_node_in_group(PowerSystem.GROUP) as PowerSystem
	expect(power != null, "power system present")
	hm.holo.set_powered(true)
	for c: PowerSystem.Circuit in PowerSystem.Circuit.values():
		if c == PowerSystem.Circuit.DISPLAYS:
			power.circuit_powered.emit(c, false)
	await _frames(1)
	expect(hm.holo.visible, "does not go dark when DISPLAYS is unpowered")
	expect(hm.holo.get_node_or_null("PowerSink") == null, "no display-power sink")
	disp.free()
