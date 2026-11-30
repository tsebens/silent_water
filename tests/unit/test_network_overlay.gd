extends TestCase
## Connected/not-connected overlay on NetworkBaseLayer. Junctions 1-2-3-4 in a chain (lines 10, 12, 11),
## source at 1; sites 100 (junction 1) and 200 (junction 4).

const J := NetworkJunction.BreakerState


func _record() -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2, 3, 4]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		j.position = Vector3(id * 100.0, -100.0, 0.0)
		r.junctions.append(j)
	_line(r, 10, 1, 2)
	_line(r, 12, 2, 3)
	_line(r, 11, 3, 4)
	var s: NetworkSource = NetworkSource.new()
	s.id = 1
	s.junction_id = 1
	s.strength = 400.0
	r.sources.append(s)
	r.site_junctions = {&"sensor_array_100": 1, &"lab_200": 4}
	return r


func _line(r: NetworkRecord, id: int, a: int, b: int) -> void:
	var l: NetworkLine = NetworkLine.new()
	l.id = id
	l.from_junction = a
	l.to_junction = b
	l.polyline = PackedVector3Array([Vector3(a * 100.0, -100, 0), Vector3(b * 100.0, -100, 0)])
	r.lines.append(l)
	var j: NetworkJunction = r.junction(a)
	j.line_ids.append(id)
	j.breaker_states.append(J.CLOSED)


## Returns [net, picture, layer].
func _make() -> Array:
	var n: NetworkSystem = NetworkSystem.new()
	n.setup(_record())
	n.attach_site(&"sensor_array_100", 1)
	n.attach_site(&"lab_200", 4)
	var p: NetworkPicture = NetworkPicture.new()
	p.bind(n)
	var layer: NetworkBaseLayer = NetworkBaseLayer.new()
	runner.add_child(layer)
	layer.build(n.network_record())
	layer.bind_overlay(p, n)
	return [n, p, layer]


func _free(a: Array) -> void:
	(a[0] as Node).free()
	(a[1] as Node).free()
	(a[2] as Node).free()


func _marker_connected(layer: NetworkBaseLayer) -> Dictionary:
	var out: Dictionary = {}
	for m: MeshInstance3D in layer.junction_markers():
		out["j%d" % int(m.get_meta(&"junction_id"))] = bool(m.get_meta(&"connected"))
	for m: MeshInstance3D in layer.site_markers():
		out[String(m.get_meta(&"site_id"))] = bool(m.get_meta(&"connected"))
	return out


func test_cut_line_splits_the_states() -> void:
	var a: Array = _make()
	var n: NetworkSystem = a[0]
	var layer: NetworkBaseLayer = a[2]
	n.request_connect(1)
	n.request_switch(12, false)  # cut between 2 and 3
	for id: int in [10]:
		expect(layer.line_connected(id), "line %d on the sub's side" % id)
	for id: int in [12, 11]:
		expect(not layer.line_connected(id), "line %d off it" % id)
	var m: Dictionary = _marker_connected(layer)
	expect(m["j1"] and m["j2"] and m["sensor_array_100"], "near side connected")
	expect(not m["j3"] and not m["j4"] and not m["lab_200"], "far side not connected")
	expect(layer.connected_traces().get_meta(&"segments") == 1 and layer.not_connected_traces().get_meta(&"segments") == 2, "trace meshes split")
	_free(a)


func test_every_cause_gives_the_same_state() -> void:
	var results: Array = []
	for cause: String in ["unpowered", "cut", "tripped", "destroyed"]:
		var a: Array = _make()
		var n: NetworkSystem = a[0]
		var layer: NetworkBaseLayer = a[2]
		n.request_connect(1)
		match cause:
			"unpowered":
				n.request_switch(11, false)
			"cut":
				n.graph.set_line_broken(11, true)
			"tripped":
				n.graph.set_breaker_state(11, J.TRIPPED)
			"destroyed":
				n.graph.set_breaker_state(11, J.BLOWN)
		results.append([layer.junction_connected(4), layer.line_connected(11), layer.site_connected(&"lab_200"), _marker_connected(layer)["j4"]])
		_free(a)
	for r: Array in results:
		expect_eq(r, [false, false, false, false], "not connected")
		expect_eq(r, results[0], "identical")


func test_colours_from_tuning_and_palette() -> void:
	var a: Array = _make()
	var n: NetworkSystem = a[0]
	var layer: NetworkBaseLayer = a[2]
	n.request_connect(1)
	n.request_switch(12, false)
	var t: NetworkOverlayTuning = layer.tuning
	var pal: Palette = Palette.main()
	var amber: Color = pal.color(&"light_infra_amber")
	var yellow: Color = pal.color(&"light_infra_yellow")
	var by_id: Dictionary = {}
	for m: MeshInstance3D in layer.junction_markers():
		by_id[int(m.get_meta(&"junction_id"))] = layer.marker_color(m)
	expect(by_id[1].is_equal_approx(t.connected_color(amber)), "connected cube")
	expect(by_id[4].is_equal_approx(t.not_connected_color(amber)), "not-connected cube")
	expect(by_id[1].v > amber.v, "connected is brighter than base")
	expect_near(by_id[4].r / amber.r, 0.4, 0.05)
	for m: MeshInstance3D in layer.site_markers():
		var want: Color = t.connected_color(yellow) if m.get_meta(&"site_id") == &"sensor_array_100" else t.not_connected_color(yellow)
		expect(layer.marker_color(m).is_equal_approx(want), "glyph colour")
	expect((layer.connected_traces().material_override as StandardMaterial3D).albedo_color.is_equal_approx(t.connected_color(amber)), "connected trace")
	expect((layer.not_connected_traces().material_override as StandardMaterial3D).albedo_color.is_equal_approx(t.not_connected_color(amber)), "dim trace")
	_free(a)


func test_disconnect_reverts_at_once() -> void:
	var a: Array = _make()
	var n: NetworkSystem = a[0]
	var layer: NetworkBaseLayer = a[2]
	var t: NetworkOverlayTuning = layer.tuning
	n.request_connect(1)
	expect(layer.overlay_active(), "overlay on while live")
	n.request_disconnect()
	expect(not layer.overlay_active(), "overlay off")
	expect(layer.trace_instance().visible, "base traces back")
	for m: MeshInstance3D in layer.junction_markers():
		expect(layer.marker_color(m).is_equal_approx(t.base_color(t.junction_swatch)), "cube base")
	for m: MeshInstance3D in layer.site_markers():
		expect(layer.marker_color(m).is_equal_approx(t.base_color(t.site_swatch)), "glyph base")
	_free(a)


func test_base_colours_with_no_picture() -> void:
	var layer: NetworkBaseLayer = NetworkBaseLayer.new()
	runner.add_child(layer)
	layer.build(_record())
	expect(not layer.overlay_active(), "no picture, no overlay")
	expect(not layer.line_connected(10), "nothing connected")
	expect(layer.marker_color(layer.junction_markers()[0]).is_equal_approx(NetworkBaseLayer.cube_color()), "base")
	layer.free()


func test_graph_changes_update_while_connected() -> void:
	var a: Array = _make()
	var n: NetworkSystem = a[0]
	var layer: NetworkBaseLayer = a[2]
	n.request_connect(1)
	expect(layer.line_connected(11), "whole chain connected")
	n.graph.set_line_broken(12, true)
	expect(not layer.line_connected(11) and not layer.junction_connected(4), "cut updates")
	expect(not _marker_connected(layer)["j4"], "marker updates")
	n.graph.set_line_broken(12, false)
	expect(layer.line_connected(11) and _marker_connected(layer)["j4"], "splice updates")
	n.request_switch(11, false)
	n.request_reset(11)
	_free(a)


func test_both_holograms_share_the_layer() -> void:
	var game: Game = (load("res://src/game/game.tscn") as PackedScene).instantiate() as Game
	runner.add_child(game)
	game.start_session()
	for path: String in ["Interior/Stations/Maps/MapTable/TableHolo", "Interior/Stations/Maps/PilotHolo"]:
		var h: HoloMap = game.get_node(path) as HoloMap
		expect(h.network_layer() != null and h.network_layer().tuning != null, path + " carries the overlay layer")
	game.end_session()
	game.free()
