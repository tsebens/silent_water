extends TestCase
## JunctionReadout, JunctionHum and RouteMarkerView: readout text, palette-role marker colours, the hum gate.


## Junctions 1 - 2 - 3 in a row; a source at 1 (100 A). Lines 10 (1->2) and 11 (2->3).
func _net() -> NetworkSystem:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2, 3]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		r.junctions.append(j)
	for pair: Array in [[10, 1, 2], [11, 2, 3]]:
		var l: NetworkLine = NetworkLine.new()
		l.id = pair[0]
		l.from_junction = pair[1]
		l.to_junction = pair[2]
		r.lines.append(l)
	var s: NetworkSource = NetworkSource.new()
	s.id = 1
	s.junction_id = 1
	s.strength = 100.0
	r.sources.append(s)
	var net: NetworkSystem = NetworkSystem.new()
	net.setup(r)
	return net


func test_readout_live() -> void:
	var net: NetworkSystem = _net()
	expect_eq(JunctionReadout.health(net.graph, 2), JunctionReadout.Health.LIVE)
	expect_eq(JunctionReadout.text_for(net.graph, 2), "POWER 100 A\nNET OK 2/2")
	net.free()


func test_readout_dead() -> void:
	var net: NetworkSystem = _net()
	net.graph.set_line_broken(10, true)
	expect_eq(JunctionReadout.health(net.graph, 3), JunctionReadout.Health.DEAD)
	expect_eq(JunctionReadout.text_for(net.graph, 3), "POWER 0 A\nNET DEAD 0/1")
	net.free()


func test_readout_degraded() -> void:
	var net: NetworkSystem = _net()
	net.graph.set_line_broken(11, true)
	expect_eq(JunctionReadout.health(net.graph, 2), JunctionReadout.Health.DEGRADED)
	expect_eq(JunctionReadout.text_for(net.graph, 2), "POWER 100 A\nNET DEGRADED 1/2")
	net.free()


func test_readout_null_graph_is_dead() -> void:
	expect_eq(JunctionReadout.text_for(null, 1), "POWER 0 A\nNET DEAD 0/0")


func test_readout_swatches_are_palette_roles() -> void:
	var pal: Palette = Palette.main()
	for h: int in [JunctionReadout.Health.LIVE, JunctionReadout.Health.DEGRADED, JunctionReadout.Health.DEAD]:
		expect(pal.has(JunctionReadout.swatch_for(h as JunctionReadout.Health)), "readout swatch %d" % h)


func test_marker_swatches_are_palette_roles() -> void:
	var pal: Palette = Palette.main()
	expect_eq(RouteMarkerView.marker_swatch(true), &"light_infra_amber")
	expect_eq(RouteMarkerView.marker_swatch(false), &"light_infra_red")
	expect(pal.has(RouteMarkerView.marker_swatch(true)))
	expect(pal.has(RouteMarkerView.marker_swatch(false)))


func test_marker_view_paints_palette_colours() -> void:
	var net: NetworkSystem = _net()
	net.graph.line(10).markers = PackedVector3Array([Vector3.ZERO, Vector3(1, 0, 0)])
	var view: RouteMarkerView = RouteMarkerView.new()
	view.line_id = 10
	view.bind(net.graph, net.tuning)
	expect_eq(view.marker_count(), 2)
	var pal: Palette = Palette.main()
	var m: StandardMaterial3D = _lamp_material(view, 0)
	expect_eq(m.albedo_color, pal.color(&"light_infra_amber"))
	net.graph.set_line_broken(10, true)
	view._on_changed()
	m = _lamp_material(view, 0)
	expect_eq(m.albedo_color, pal.color(&"light_infra_red"))
	view.free()
	net.free()


func _lamp_material(view: RouteMarkerView, i: int) -> StandardMaterial3D:
	var lamp: Node = view._marks[i].get_node_or_null(^"Lamp")
	var meshes: Array[Node] = lamp.find_children("*", "MeshInstance3D", true, false)
	return (meshes[0] as MeshInstance3D).material_override as StandardMaterial3D


func test_hum_gate_follows_live_state() -> void:
	var net: NetworkSystem = _net()
	expect(JunctionHum.should_hum(net.graph, 3))
	net.graph.set_line_broken(11, true)
	expect(not JunctionHum.should_hum(net.graph, 3), "dead junction is silent")
	expect(JunctionHum.should_hum(net.graph, 2), "other side stays live")
	net.graph.set_line_broken(11, false)
	net.graph.set_breaker_on(10, false)
	expect(not JunctionHum.should_hum(net.graph, 2))
	expect(not JunctionHum.should_hum(null, 2))
	net.free()
