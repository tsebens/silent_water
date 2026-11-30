extends TestCase
## NetworkBaseLayer: one trace per line, a cube per junction (sized by class), a glyph per site by type,
## palette colours, no live/dead state, and both holograms carry it.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")


func _record() -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	for i: int in range(3):
		var j: NetworkJunction = NetworkJunction.new()
		j.id = i + 1
		j.size = i as NetworkJunction.Size
		j.position = Vector3(i * 100.0, -100.0, 0.0)
		r.junctions.append(j)
	for i: int in range(2):
		var l: NetworkLine = NetworkLine.new()
		l.id = 10 + i
		l.from_junction = i + 1
		l.to_junction = i + 2
		l.live = i == 0
		l.polyline = PackedVector3Array([Vector3(i * 100.0, -100, 0), Vector3(i * 100.0 + 50, -100, 10), Vector3(i * 100.0 + 100, -100, 0)])
		r.lines.append(l)
	r.site_junctions = {&"sensor_array_1": 1, &"deterrent_pylon_1": 2, &"air_depot_1": 3, &"drone_bay_1": 1, &"lab_1": 2, &"research_station_1": 3}
	return r


func _layer() -> NetworkBaseLayer:
	var layer: NetworkBaseLayer = NetworkBaseLayer.new()
	runner.add_child(layer)
	layer.build(_record())
	return layer


func test_one_trace_per_line() -> void:
	var layer: NetworkBaseLayer = _layer()
	var t: MeshInstance3D = layer.trace_instance()
	expect_eq(int(t.get_meta(&"line_count")), 2, "a trace per line")
	expect_eq(int(t.get_meta(&"segments")), 4, "segments follow each polyline")
	layer.free()


func test_cube_per_junction_sized_by_class() -> void:
	var layer: NetworkBaseLayer = _layer()
	var cubes: Array[MeshInstance3D] = layer.junction_markers()
	expect_eq(cubes.size(), 3, "a cube per junction")
	var last: float = 0.0
	for c: MeshInstance3D in cubes:
		var edge: float = (c.mesh as BoxMesh).size.x
		expect(edge > last, "field < trunk < hub")
		last = edge
	layer.free()


func test_glyph_per_site_by_type() -> void:
	var layer: NetworkBaseLayer = _layer()
	var got: Dictionary = {}
	for g: MeshInstance3D in layer.site_markers():
		got[g.get_meta(&"site_id")] = g.get_meta(&"glyph")
	expect_eq(got.size(), 6, "a glyph per site")
	expect_eq(got[&"sensor_array_1"], &"sensor_array", "sensor array")
	expect_eq(got[&"deterrent_pylon_1"], &"pylon", "pylon")
	expect_eq(got[&"air_depot_1"], &"air_depot", "air depot")
	expect_eq(got[&"drone_bay_1"], &"drone_bay", "drone bay")
	expect_eq(got[&"lab_1"], &"lab", "lab")
	expect_eq(got[&"research_station_1"], &"research_station", "research station")
	layer.free()


func test_colours_from_palette_and_no_live_state() -> void:
	var layer: NetworkBaseLayer = _layer()
	var pal: Palette = Palette.main()
	expect((layer.trace_instance().material_override as StandardMaterial3D).albedo_color.is_equal_approx(pal.color(&"light_infra_amber")), "trace amber")
	expect((layer.junction_markers()[0].material_override as StandardMaterial3D).albedo_color.is_equal_approx(pal.color(&"light_infra_amber")), "cube amber")
	expect((layer.site_markers()[0].material_override as StandardMaterial3D).albedo_color.is_equal_approx(pal.color(&"light_infra_yellow")), "glyph yellow")
	# Lines differ in `live`, yet the layer draws them alike: it holds one trace mesh and no per-line state.
	for p: Dictionary in layer.get_property_list():
		var n: String = String(p["name"])
		expect(not (n.contains("live") or n.contains("dead")), "no live/dead property: " + n)
	layer.free()


func test_both_holograms_carry_the_layer() -> void:
	var game: Game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	game.start_session()
	var table: HoloMap = game.get_node("Interior/Stations/Maps/MapTable/TableHolo") as HoloMap
	var pilot: HoloMap = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	expect(table.show_network and table.network_layer() != null, "table carries the layer")
	expect(pilot.show_network and pilot.network_layer() != null, "pilot carries the layer")
	game.end_session()
	game.free()
