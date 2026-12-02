extends TestCase
## The generated pilot station placed in the sub (#483): one of each part, the old gauge pods gone, the speed gauge
## scaled to the model, the bilge lamp and the switches live, and the seated eye 1.15 m above the floor.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var game: Game
var ctl: SubController


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	ctl = game.get_node("SubController") as SubController
	ctl.enabled = false
	runner.add_child(game)
	game.start_session()


func after_each() -> void:
	game.end_session()
	game.free()


func _count(root: Node, type_name: StringName) -> int:
	var n: int = 1 if root.is_class(type_name) or (root.get_script() != null and (root.get_script() as Script).get_global_name() == type_name) else 0
	for c: Node in root.get_children():
		n += _count(c, type_name)
	return n


func _pilot() -> Node3D:
	return game.get_node("Interior/Stations/Pilot") as Node3D


func test_one_of_each_and_no_old_pods() -> void:
	var interior: Node = game.get_node("Interior")
	expect_eq(_count(interior, &"PilotSeat"), 1, "one pilot seat")
	expect_eq(_count(interior, &"DepthFinder"), 1, "one depth finder, restored by #686")
	expect_eq(_count(interior, &"MultiDisplay"), 1, "one multidisplay")
	expect_eq(_count(interior, &"Navball"), 1, "one navball")
	var warning_lamps: int = 0
	for a: Node in _pilot().get_node("Anchors").get_children():
		if a is IndicatorLamp:
			warning_lamps += 1
	expect_eq(warning_lamps, 3, "three warning lamps (the lit toggles' own lamps sit inside them)")
	expect_eq(_count(interior.get_node("Stations/Maps/PilotHolo").get_parent(), &"HoloMap"), 2, "pilot and table holograms")
	for gone: String in ["LeftPod", "RightPod", "CenterPod"]:
		expect(_pilot().get_node_or_null(gone) == null, "%s is gone" % gone)
	for path: String in ["Seat", "Throttle", "Rudder", "Planes", "Strip"]:
		expect(_pilot().get_node_or_null(path) != null, "%s resolves" % path)
	expect_eq(_count(_pilot(), &"Gauge"), 1, "one analogue dial: the noise repeater")
	expect_eq(_count(_pilot(), &"DigitalGauge"), 1, "and the digital speed gauge")


func test_speed_gauge_scale_is_the_models_top_speed() -> void:
	var g: DigitalGauge = _pilot().get_node("Anchors/SpeedGauge/Screen") as DigitalGauge
	await runner.get_tree().process_frame
	await runner.get_tree().process_frame
	var top: float = ctl.model.top_forward_speed()
	var lim: Vector2 = g.value.limits(g.scale_reading)
	expect_near(lim.y, top, 0.001, "max is top speed")
	expect_near(lim.x, -top, 0.001, "min is minus top speed")


func test_full_throttle_ends_the_line_and_the_hand_follows_speed() -> void:
	var g: DigitalGauge = _pilot().get_node("Anchors/SpeedGauge/Screen") as DigitalGauge
	await runner.get_tree().process_frame
	await runner.get_tree().process_frame
	var top: float = ctl.model.top_forward_speed()
	expect_near(g.angle2_for(1.0), g.value2.sweep_deg * 0.5, 0.001, "full throttle puts the line at the end of its sweep")
	expect_near(g.angle2_for(-1.0), -g.value2.sweep_deg * 0.5, 0.001, "full astern puts it at the other end")
	expect_near(g.angle2_for(0.0), 0.0, 0.001, "idle is at the top")
	expect_near(g.angle_for(0.0), 0.0, 0.001, "stopped: the hand is at the top")
	expect_near(g.angle_for(top), g.value.sweep_deg * 0.5, 0.001, "top speed: the hand is at the end of its sweep")
	expect(g.angle_for(top * 0.5) > 0.0 and g.angle_for(top * 0.5) < g.angle_for(top), "the hand moves with speed")


func test_bilge_lamp_lights_over_threshold() -> void:
	var lamp: IndicatorLamp = _pilot().get_node("Anchors/BilgeLamp") as IndicatorLamp
	var drv: ThresholdLamp = _pilot().get_node("Drivers/BilgeLampDriver") as ThresholdLamp
	ctl.model.bilge_water_t = 0.0
	ctl.bilge_water_t = 0.0
	drv.update()
	expect(not lamp.lit, "dry: unlit")
	var wet: float = 0.25 * ctl.model.max_surfaceable_bilge_t() + 0.5
	ctl.bilge_water_t = wet
	drv.update()
	expect(lamp.lit, "over a quarter of the limit: lit")


func test_switches_change_the_lights() -> void:
	var head: Light3D = game.get_node("Interior/Lights/Headlight") as Light3D
	var ext: Interactable = _pilot().get_node("Anchors/ExternalLightSwitch") as Interactable
	var ext_col: Interactable = _pilot().get_node("Anchors/ExternalColourSwitch") as Interactable
	var cab: Interactable = _pilot().get_node("Anchors/CabinLightSwitch") as Interactable
	var cab_col: Interactable = _pilot().get_node("Anchors/CabinColourSwitch") as Interactable
	var hs: HeadlightSwitch = _pilot().get_node("HeadlightSwitch") as HeadlightSwitch
	var cs: CabinSwitch = game.get_node("CabinSwitch") as CabinSwitch
	var lights: CabinLights = game.get_node("CabinLights") as CabinLights
	hs.update()
	cs.update()
	expect(head.visible, "headlight starts on")
	expect(lights.enabled, "cabin lights start on")
	ext.host_set_value(0.0)
	hs.update()
	expect(not head.visible, "external switch off: headlight off")
	ext.host_set_value(1.0)
	ext_col.host_set_value(1.0)
	hs.update()
	expect(head.visible, "back on")
	var pl: PaletteLight = head.get_node("PaletteLight") as PaletteLight
	expect(pl.stealth, "colour switch up: the headlight goes red")
	cab.host_set_value(0.0)
	cs.update()
	expect(not lights.enabled, "cabin switch off: cabin lights off")
	cab.host_set_value(1.0)
	cab_col.host_set_value(1.0)
	cs.update()
	expect(lights.enabled and lights.stealth, "cabin on and red")


func test_seated_eye_is_1_15_m_above_the_floor_on_the_centreline() -> void:
	var seat: PilotSeat = _pilot().get_node("Seat") as PilotSeat
	var sit: Vector3 = seat.sit_point.global_position
	var origin: Vector3 = SubLayout.position(&"pilot")
	expect_near(sit.x, 0.0, 0.001, "sit point on the centreline")
	expect(sit.is_equal_approx(origin), "sit point at the program's pilot position, got %s" % sit)
	expect_near(seat.eye_height, 1.15, 0.0001, "eye height 1.15 m")
	expect_near(sit.y + seat.eye_height - origin.y, 1.15, 0.0001, "eye is 1.15 m above the floor")


func test_hologram_sits_at_the_anchor() -> void:
	var holo: Node3D = game.get_node("Interior/Stations/Maps/PilotHolo") as Node3D
	var anchor: Node3D = _pilot().get_node("Anchors/HologramAnchor") as Node3D
	expect(holo.global_position.is_equal_approx(anchor.global_position), "holo at %s, anchor at %s" % [holo.global_position, anchor.global_position])


func _toggle_click(sw: Interactable) -> void:
	var before: float = sw.get_value()
	var me: Player = game.local_player()
	me.press_interact(sw)
	me.release_interact()
	expect(not is_equal_approx(sw.get_value(), before), "%s flipped by a click" % sw.name)


func test_armrest_toggles_drive_the_real_switch_nodes() -> void:
	var head: Light3D = game.get_node("Interior/Lights/Headlight") as Light3D
	var pl: PaletteLight = head.get_node("PaletteLight") as PaletteLight
	var lights: CabinLights = game.get_node("CabinLights") as CabinLights
	var hs: HeadlightSwitch = _pilot().get_node("HeadlightSwitch") as HeadlightSwitch
	var cs: CabinSwitch = game.get_node("CabinSwitch") as CabinSwitch
	var seat: Node = _pilot().get_node("Seat")
	for n: String in ["ExternalLightSwitch", "ExternalColourSwitch", "CabinLightSwitch", "CabinColourSwitch"]:
		var sw: Interactable = _pilot().get_node("Anchors/" + n) as Interactable
		expect(seat.is_ancestor_of(sw) or _pilot().get_node("Anchors").is_ancestor_of(sw), n + " resolves")
	expect(hs.power == _pilot().get_node("Anchors/ExternalLightSwitch"), "headlight power bound to the armrest toggle")
	expect(hs.colour == _pilot().get_node("Anchors/ExternalColourSwitch"), "headlight colour bound to the armrest toggle")
	expect(cs.power == _pilot().get_node("Anchors/CabinLightSwitch"), "cabin power bound to the armrest toggle")
	expect(cs.stealth_switch == _pilot().get_node("Anchors/CabinColourSwitch"), "cabin colour bound to the armrest toggle")
	var ext: Interactable = hs.power
	_toggle_click(ext)
	hs.update()
	expect(not head.visible, "external toggle off: headlight off")
	_toggle_click(ext)
	hs.update()
	expect(head.visible, "external toggle on: headlight on")
	_toggle_click(hs.colour)
	hs.update()
	expect(pl.stealth, "external colour toggle: red")
	_toggle_click(hs.colour)
	hs.update()
	expect(not pl.stealth, "external colour toggle: halogen")
	_toggle_click(cs.power)
	cs.update()
	expect(not lights.enabled, "cabin toggle off")
	_toggle_click(cs.power)
	cs.update()
	expect(lights.enabled, "cabin toggle on")
	_toggle_click(cs.stealth_switch)
	cs.update()
	expect(lights.stealth, "cabin colour toggle: red")
	_toggle_click(cs.stealth_switch)
	cs.update()
	expect(not lights.stealth, "cabin colour toggle: standard")


func test_co2_and_low_o2_lamps_light_on_their_conditions() -> void:
	var ls: LifeSupportReadouts = game.get_node("Interior/LifeSupportReadouts") as LifeSupportReadouts
	var co2: ThresholdLamp = _pilot().get_node("Drivers/Co2LampDriver") as ThresholdLamp
	var o2: ThresholdLamp = _pilot().get_node("Drivers/LowO2LampDriver") as ThresholdLamp
	var co2_lamp: IndicatorLamp = _pilot().get_node("Anchors/Co2Lamp") as IndicatorLamp
	var o2_lamp: IndicatorLamp = _pilot().get_node("Anchors/LowO2Lamp") as IndicatorLamp
	ls.co2_ppm = 400.0
	ls.o2_level = 1.0
	co2.update()
	o2.update()
	expect(not co2_lamp.lit and not o2_lamp.lit, "fresh air: both unlit")
	ls.co2_ppm = 8000.0
	co2.update()
	expect(co2_lamp.lit, "CO2 over the steady line: lit")
	expect(not o2_lamp.lit, "O2 lamp independent")
	ls.co2_ppm = 400.0
	ls.o2_level = 0.2
	co2.update()
	o2.update()
	expect(not co2_lamp.lit, "CO2 back down: unlit")
	expect(o2_lamp.lit, "O2 under a quarter: lit")


func test_every_driver_export_is_bound_after_start() -> void:
	var drivers: Array[Node] = []
	for root: Node in [game, game.get_node("Interior")]:
		for n: Node in root.find_children("*", "", true, false):
			if n is HeadlightSwitch or n is CabinSwitch or n is ThresholdLamp:
				drivers.append(n)
	expect(drivers.size() >= 5, "found the switch and lamp drivers")
	for d: Node in drivers:
		var props: Array[String] = []
		if d is ThresholdLamp:
			props.append("lamp")
		elif d is HeadlightSwitch:
			props.append_array(["light", "power", "colour"])
		else:
			props.append_array(["lights", "power", "stealth_switch"])
		for p: String in props:
			expect(d.get(p) != null, "%s.%s is bound" % [d.name, p])
		for p: String in props:
			var target: Node = d.get(p) as Node
			if target != null:
				expect(target.is_inside_tree() and not str(target.get_path()).contains("Strip"), "%s.%s is live and off the old strip" % [d.name, p])


func test_pilot_holo_framing_follows_sub_closer_and_narrower() -> void:
	var pilot: HoloMap = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	var table: HoloMap = game.get_node("Interior/Stations/Maps/MapTable/TableHolo") as HoloMap
	await runner.get_tree().process_frame
	expect(pilot.follow_sub, "pilot hologram follows the sub")
	expect(pilot.meters_per_unit >= pilot.min_meters_per_unit and pilot.meters_per_unit <= pilot.max_meters_per_unit, "scale inside its own zoom exports")
	expect_near(pilot.min_meters_per_unit, table.min_meters_per_unit, 0.0001, "same zoom floor as the table")
	expect_near(pilot.max_meters_per_unit, table.max_meters_per_unit, 0.0001, "same zoom ceiling as the table")
	var pilot_scope: float = pilot.meters_per_unit * pilot.clip_rx
	var table_scope: float = table.meters_per_unit * table.clip_rx
	expect(pilot_scope < table_scope, "pilot scope (%s m) narrower than the table's (%s m)" % [pilot_scope, table_scope])
	var sub_pos: Vector3 = game.sub_frame.sub_transform.origin
	var d: Vector3 = pilot.to_display(sub_pos)
	expect(Vector2(d.x, d.z).length() < 0.001, "sub sits at the centre of the pilot hologram")
	expect(pilot.readout_label() == null and pilot.command_card_label() == null, "no command card on the pilot hologram")
	var script: Script = pilot.get_script() as Script
	var names: Array[String] = []
	for m: Dictionary in script.get_script_method_list():
		names.append(str(m["name"]))
	for banned: String in ["_input", "_unhandled_input", "_gui_input"]:
		expect(not names.has(banned), "HoloMap has no %s path" % banned)


func test_connecting_changes_pilot_and_table_markers_together() -> void:
	var pilot: HoloMap = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	var table: HoloMap = game.get_node("Interior/Stations/Maps/MapTable/TableHolo") as HoloMap
	var rec: NetworkRecord = NetworkRecord.new()
	var j: NetworkJunction = NetworkJunction.new()
	j.id = 1
	rec.junctions.append(j)
	var net: NetworkSystem = NetworkSystem.new()
	net.setup(rec)
	net.attach_site(100, 1)
	var pic: NetworkPicture = game.get_node("NetworkPicture") as NetworkPicture
	pic.bind(net)
	pic.publish_contact(100, 1, Vector3(5, -50, 5))
	table._process(0.0)
	pilot._process(0.0)
	var before_t: int = table.contacts_layer().markers().size()
	var before_p: int = pilot.contacts_layer().markers().size()
	expect_eq(before_t, before_p, "same markers before connecting")
	net.request_connect(1)
	pic.publish_contact(100, 1, Vector3(9, -50, 5))
	table._process(0.0)
	pilot._process(0.0)
	var after_t: int = table.contacts_layer().markers().size()
	var after_p: int = pilot.contacts_layer().markers().size()
	expect(after_t != before_t or table.readout_label().text == "NETWORK · LIVE", "connecting changes the table's picture")
	expect_eq(after_p, after_t, "pilot markers change together with the table's")
	net.free()
