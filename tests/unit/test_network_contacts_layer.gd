extends TestCase
## NetworkContactsLayer: square blips, solid live, outlines frozen (none removed), outline brightness follows
## the model's age intensity to the floor, the back panel readout, and the pilot's hologram.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var _t: int = 0


func _record() -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		r.junctions.append(j)
	var l: NetworkLine = NetworkLine.new()
	l.id = 10
	l.from_junction = 1
	l.to_junction = 2
	r.lines.append(l)
	r.junction(1).line_ids.append(10)
	r.junction(1).breaker_states.append(NetworkJunction.BreakerState.CLOSED)
	return r


## Returns [net, picture, layer] with three contacts published while connected.
func _make() -> Array:
	_t = 0
	var n: NetworkSystem = NetworkSystem.new()
	n.setup(_record())
	n.attach_site(100, 1)
	var p: NetworkPicture = NetworkPicture.new()
	p.clock = func() -> int: return _t
	p.bind(n)
	n.request_connect(1)
	for i: int in range(3):
		p.publish_contact(100, 1, Vector3(i * 10, -50, 0))
	var layer: NetworkContactsLayer = NetworkContactsLayer.new()
	runner.add_child(layer)
	layer.bind(p)
	return [n, p, layer]


func _free(parts: Array) -> void:
	(parts[2] as Node).free()
	(parts[0] as Node).free()
	(parts[1] as Node).free()


func test_live_solid_then_outline_without_removal() -> void:
	var parts: Array = _make()
	var n: NetworkSystem = parts[0]
	var layer: NetworkContactsLayer = parts[2]
	var live: Array[MeshInstance3D] = layer.markers()
	expect_eq(live.size(), 3, "a marker per contact")
	for m: MeshInstance3D in live:
		expect(NetworkContactsLayer.is_solid(m), "live is solid")
		expect(m.mesh is BoxMesh, "solid square")
		expect_eq((m.mesh as BoxMesh).size.x, (m.mesh as BoxMesh).size.z, "square footprint")
	n.request_disconnect()
	var frozen: Array[MeshInstance3D] = layer.markers()
	expect_eq(frozen.size(), 3, "no marker removed")
	for m: MeshInstance3D in frozen:
		expect(not NetworkContactsLayer.is_solid(m), "frozen is outline")
		expect(live.has(m), "same marker, restyled")
		expect(not (m.mesh is BoxMesh), "outline mesh differs from the solid one")
	_free(parts)


func test_outline_brightness_follows_intensity_and_floor() -> void:
	var parts: Array = _make()
	var n: NetworkSystem = parts[0]
	var p: NetworkPicture = parts[1]
	var layer: NetworkContactsLayer = parts[2]
	n.request_disconnect()
	_t = int(p.tuning.fall_time_s * 500.0)
	layer.refresh()
	var want: float = p.tuning.intensity(p.frozen_age_s())
	expect(want < 1.0 and want > p.tuning.floor_intensity, "mid-fade")
	for m: MeshInstance3D in layer.markers():
		expect_near(NetworkContactsLayer.brightness(m), want, 0.0001, "brightness is the age intensity")
		expect_near(((m.material_override as StandardMaterial3D).albedo_color.a), want, 0.0001, "drawn at it")
	_t = int(p.tuning.fall_time_s * 100000.0)
	layer.refresh()
	for m: MeshInstance3D in layer.markers():
		expect_near(NetworkContactsLayer.brightness(m), p.tuning.floor_intensity, 0.0001, "never below the floor")
	_free(parts)


func test_readout_live_then_minutes_ago() -> void:
	var parts: Array = _make()
	var n: NetworkSystem = parts[0]
	var layer: NetworkContactsLayer = parts[2]
	expect_eq(layer.readout(), "NETWORK · LIVE")
	n.request_disconnect()
	_t = 3 * 60 * 1000 + 500
	expect_eq(layer.readout(), "NETWORK · 3 MIN AGO")
	_free(parts)


func test_holograms_build_the_same_markers_from_the_model() -> void:
	var game: Game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	game.start_session()
	var table: HoloMap = game.get_node("Interior/Stations/Maps/MapTable/TableHolo") as HoloMap
	var pilot: HoloMap = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	expect(table.contacts_layer() != null and pilot.contacts_layer() != null, "both carry the layer")
	var pic: NetworkPicture = game.get_node("NetworkPicture") as NetworkPicture
	var net: NetworkSystem = NetworkSystem.new()
	net.setup(_record())
	net.attach_site(100, 1)
	pic.bind(net)
	net.request_connect(1)
	pic.publish_contact(100, 1, Vector3(5, -50, 5))
	pic.publish_contact(100, 1, Vector3(9, -50, 5))
	table._process(0.0)
	pilot._process(0.0)
	expect_eq(table.contacts_layer().markers().size(), 2, "table markers")
	expect_eq(pilot.contacts_layer().markers().size(), 2, "pilot markers")
	expect_eq(table.readout_label().text, "NETWORK · LIVE", "table back panel readout")
	game.end_session()
	game.free()
	net.free()
