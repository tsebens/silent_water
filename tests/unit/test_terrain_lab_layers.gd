extends TestCase
## Terrain Lab overlays and hover readout: each layer model turns a small synthetic output into texture or marker
## data, the readout model answers for a world position (and off the map), and toggles round-trip.


## 5 x 4 grid, 10 m cells, a ramp: height -100 + 20 * i (rises along +x, slope 2 → 63.4°).
func _out() -> TerrainOutput:
	var o: TerrainOutput = TerrainOutput.new()
	o.height = TerrainGrid.create(5, 4, 10.0)
	o.sediment = TerrainGrid.create(5, 4, 10.0, 0.0)
	var cliff: TerrainGrid = TerrainGrid.create(5, 4, 10.0, INF)
	for j: int in 4:
		for i: int in 5:
			o.height.set_cell(i, j, -100.0 + 20.0 * i)
			o.sediment.set_cell(i, j, 2.0 if i >= 3 else 0.0)
			cliff.set_cell(i, j, 40.0 * i)
	o.features = {&"cliff": cliff, &"cave": TerrainGrid.create(5, 4, 10.0, INF)}
	o.territory.resize(20)
	o.territory.fill(0)
	o.territory[o.height.index(4, 2)] = 1
	o.start = Vector3(-20.0, 10.0, -100.0)  # (x, z, y)
	o.apex_seed = Vector3(20.0, 0.0, -20.0)
	var p: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
	p.id = &"lab"
	p.x = 10.0
	p.z = -5.0
	p.y = -60.0
	p.footprint_m = 20.0
	o.placements = {&"lab": p}
	return o


func test_heat_map_runs_from_hot_at_zero_to_nothing_at_range() -> void:
	expect(TerrainLabLayerModel.heat_color(0.0).a > 0.8, "zero distance is nearly opaque")
	expect_eq(TerrainLabLayerModel.heat_color(TerrainLabLayerModel.HEAT_RANGE_M), Color.TRANSPARENT)
	expect_eq(TerrainLabLayerModel.heat_color(INF), Color.TRANSPARENT)
	var mid: float = TerrainLabLayerModel.heat_color(TerrainLabLayerModel.HEAT_RANGE_M / 2.0).a
	expect_near(mid, 0.425, 0.001)
	var cols: PackedColorArray = TerrainLabLayerModel.new().cell_colors(&"cliff", _out())
	expect(cols[0].a > cols[1].a, "nearer cells are stronger")
	var none: PackedColorArray = TerrainLabLayerModel.new().cell_colors(&"cave", _out())
	for c: Color in none:
		expect_eq(c.a, 0.0)


func test_territory_layer_marks_exactly_the_territory_cells() -> void:
	var o: TerrainOutput = _out()
	var cols: PackedColorArray = TerrainLabLayerModel.new().cell_colors(&"territory", o)
	for q: int in 20:
		expect_eq(cols[q].a > 0.0, q == o.height.index(4, 2), "cell %d" % q)


func test_rock_and_sediment_layers_split_on_sediment_depth() -> void:
	var o: TerrainOutput = _out()
	var m: TerrainLabLayerModel = TerrainLabLayerModel.new()
	var rock: PackedColorArray = m.cell_colors(&"rock", o)
	expect(rock[o.height.index(0, 0)] != rock[o.height.index(4, 0)], "bare rock and sediment differ")
	expect_eq(rock[o.height.index(0, 0)], rock[o.height.index(2, 3)])
	var sed: PackedColorArray = m.cell_colors(&"sediment", o)
	expect_eq(sed[o.height.index(0, 0)].a, 0.0)
	expect(sed[o.height.index(4, 0)].a > 0.0, "sediment shows where there is some")


func test_candidate_layer_follows_the_mask() -> void:
	var o: TerrainOutput = _out()
	var mask: PackedByteArray = PackedByteArray()
	mask.resize(20)
	mask.fill(0)
	mask[7] = 1
	var cols: PackedColorArray = TerrainLabLayerModel.new().cell_colors(&"candidates", o, mask)
	for q: int in 20:
		expect_eq(cols[q].a > 0.0, q == 7)
	for c: Color in TerrainLabLayerModel.new().cell_colors(&"candidates", o):
		expect_eq(c.a, 0.0)


func test_contours_fall_where_height_crosses_a_spacing_multiple() -> void:
	var g: TerrainGrid = TerrainGrid.create(5, 3, 10.0)
	for j: int in 3:
		for i: int in 5:
			g.set_cell(i, j, 10.0 * i)  # 0..40 m; with 25 m spacing the crossing is between i=2 and i=3
	for i: int in 5:
		expect_eq(TerrainLabLayerModel.is_contour_cell(g, i, 1, 25.0), i == 2, "column %d" % i)
	expect(not TerrainLabLayerModel.is_contour_cell(TerrainGrid.create(3, 3, 10.0, -7.0), 1, 1, 25.0), "flat has none")


func test_footprints_and_markers_are_world_positions() -> void:
	var m: TerrainLabLayerModel = TerrainLabLayerModel.new()
	var rings: Array[Dictionary] = m.footprint_circles(_out())
	expect_eq(rings.size(), 1)
	expect_eq(rings[0]["id"], &"lab")
	expect_eq(rings[0]["center"], Vector3(10.0, -60.0, -5.0))
	expect_eq(rings[0]["radius"], 20.0)
	var marks: Array[Dictionary] = m.markers(_out())
	expect_eq(marks[0]["kind"], &"start")
	expect_eq(marks[0]["pos"], Vector3(-20.0, -100.0, 10.0))
	expect_eq(marks[1]["pos"], Vector3(20.0, -20.0, 0.0))


func test_compose_blends_active_layers_one_pixel_per_cell() -> void:
	var o: TerrainOutput = _out()
	var m: TerrainLabLayerModel = TerrainLabLayerModel.new()
	m.set_on(&"territory", true)
	var img: Image = m.compose(o)
	expect_eq(img.get_width(), 5)
	expect_eq(img.get_height(), 4)
	expect(img.get_pixel(4, 2).a > 0.0, "territory cell is painted")
	expect_near(img.get_pixel(0, 0).a, 0.0, 0.01)


func test_toggle_state_round_trips_and_ignores_junk() -> void:
	var a: TerrainLabLayerModel = TerrainLabLayerModel.new()
	a.set_on(&"territory", true)
	a.set_on(&"contours", true)
	var b: TerrainLabLayerModel = TerrainLabLayerModel.new()
	var d: Dictionary = a.to_dict()
	d["bogus"] = true
	d["cliff"] = "yes"
	b.from_dict(d)
	expect(b.is_on(&"territory") and b.is_on(&"contours"), "saved layers come back")
	expect(not b.is_on(&"cliff"), "non-bool value ignored")
	expect_eq(b.active_textured(), [&"territory", &"contours"] as Array[StringName])


func test_readout_reports_the_cell_under_the_position() -> void:
	var o: TerrainOutput = _out()
	# Grid is 40 x 30 m: x from -20 to 20, z from -15 to 15. (20, 15) is cell (4, 3).
	var r: Dictionary = TerrainLabHoverModel.read(o, 20.0, 5.0)
	expect(r["inside"], "on the map")
	expect_eq(r["cell"], Vector2i(4, 2))
	expect_eq(r["depth"], -(-100.0 + 80.0))
	expect_near(r["slope_deg"], rad_to_deg(atan(2.0)), 0.01)
	expect_eq(r["sediment"], 2.0)
	expect(r["territory"], "cell (4,2) is in the territory")
	expect_eq((r["features"] as Dictionary)[&"cliff"], 160.0)
	expect(is_inf((r["features"] as Dictionary)[&"cave"]), "no caves is infinite")
	var other: Dictionary = TerrainLabHoverModel.read(o, -20.0, -15.0)
	expect(not other["territory"], "outside the territory")
	expect_eq(other["sediment"], 0.0)
	expect_eq(other["depth"], 100.0)


func test_readout_off_the_map_and_with_no_output() -> void:
	var o: TerrainOutput = _out()
	expect(not TerrainLabHoverModel.read(o, 500.0, 0.0)["inside"], "far right")
	expect(not TerrainLabHoverModel.read(o, 0.0, -40.0)["inside"], "far back")
	expect(not TerrainLabHoverModel.read(TerrainOutput.new(), 0.0, 0.0)["inside"], "no grid")
	expect_eq(TerrainLabHoverModel.describe({"inside": false}), "off the map")
	expect(TerrainLabHoverModel.describe(TerrainLabHoverModel.read(o, 0.0, 0.0)).contains("depth"), "text names depth")


func test_pick_finds_the_surface_under_a_ray() -> void:
	var g: TerrainGrid = TerrainGrid.create(11, 11, 10.0, -50.0)
	var hit: Variant = TerrainLabHoverModel.pick(g, Vector3(10.0, 100.0, 5.0), Vector3.DOWN)
	expect(hit != null, "downward ray hits")
	expect_near((hit as Vector3).y, -50.0, 0.01)
	expect_near((hit as Vector3).x, 10.0, 0.01)
	expect(TerrainLabHoverModel.pick(g, Vector3(500.0, 100.0, 0.0), Vector3.DOWN) == null, "ray beside the map misses")
	expect(TerrainLabHoverModel.pick(g, Vector3(0.0, 100.0, 0.0), Vector3.UP) == null, "upward ray misses")


func test_landform_and_biome_layers_are_in_order_and_textured() -> void:
	for l: StringName in [TerrainLabLayerModel.LANDFORM, TerrainLabLayerModel.BIOME, TerrainLabLayerModel.DECORATIONS]:
		expect(TerrainLabLayerModel.ORDER.has(l), "%s in ORDER" % l)
	expect(TerrainLabLayerModel.TEXTURED.has(TerrainLabLayerModel.LANDFORM))
	expect(TerrainLabLayerModel.TEXTURED.has(TerrainLabLayerModel.BIOME))
	expect(not TerrainLabLayerModel.TEXTURED.has(TerrainLabLayerModel.DECORATIONS), "decorations are not a texture")
	expect_eq(TerrainLabLayerModel.LANDFORM_SWATCHES.size(), LandformClasses.COUNT)


func test_landform_layer_colours_each_class_distinctly() -> void:
	var o: TerrainOutput = _out()
	o.landform_classes.resize(20)
	for q: int in 20:
		o.landform_classes[q] = q % LandformClasses.COUNT
	var m: TerrainLabLayerModel = TerrainLabLayerModel.new()
	var cols: PackedColorArray = m.cell_colors(TerrainLabLayerModel.LANDFORM, o)
	expect_eq(cols[0], Color(Palette.main().color(&"floor_sand"), TerrainLabLayerModel.OVERLAY_ALPHA))
	expect(cols[1] != cols[2], "peak and ridge differ")
	var legend: Array[Dictionary] = m.legend(TerrainLabLayerModel.LANDFORM)
	expect_eq(legend.size(), LandformClasses.COUNT)
	expect_eq(legend[LandformClasses.PIT]["label"], "pit")
	# Without a class map the layer draws nothing.
	for c: Color in m.cell_colors(TerrainLabLayerModel.LANDFORM, _out()):
		expect_eq(c.a, 0.0)


func test_biome_layer_shows_the_dominant_biome_and_legend_lists_all() -> void:
	var o: TerrainOutput = _out()
	var bm: BiomeMap.Result = BiomeMap.Result.new()
	bm.ids = [&"mud_flat", &"reef"]
	bm.nx = 5
	bm.nz = 4
	bm.weights.resize(20 * 2)
	for q: int in 20:
		bm.weights[q * 2] = 1.0 if q % 5 < 3 else 0.0
		bm.weights[q * 2 + 1] = 0.0 if q % 5 < 3 else 1.0
	o.biome_map = bm
	var m: TerrainLabLayerModel = TerrainLabLayerModel.new()
	var cols: PackedColorArray = m.cell_colors(TerrainLabLayerModel.BIOME, o)
	expect_eq(cols[0], Color(Palette.main().color(TerrainLabLayerModel.biome_swatch(0)), TerrainLabLayerModel.OVERLAY_ALPHA))
	expect_eq(cols[4], Color(Palette.main().color(TerrainLabLayerModel.biome_swatch(1)), TerrainLabLayerModel.OVERLAY_ALPHA))
	var legend: Array[Dictionary] = m.legend(TerrainLabLayerModel.BIOME, o)
	expect_eq(legend.size(), 2)
	expect_eq(legend[0]["label"], "mud flat")
	expect_eq(m.legend(TerrainLabLayerModel.BIOME).size(), 0)


func test_decoration_toggle_round_trips() -> void:
	var a: TerrainLabLayerModel = TerrainLabLayerModel.new()
	a.set_on(TerrainLabLayerModel.DECORATIONS, true)
	a.set_on(TerrainLabLayerModel.BIOME, true)
	var b: TerrainLabLayerModel = TerrainLabLayerModel.new()
	b.from_dict(a.to_dict())
	expect(b.is_on(TerrainLabLayerModel.DECORATIONS))
	expect(b.is_on(TerrainLabLayerModel.BIOME))
	expect(not b.is_on(TerrainLabLayerModel.LANDFORM))


func test_weight_overlays_exist_per_layer_and_follow_slope_and_sediment() -> void:
	expect_eq(TerrainLabLayerModel.WEIGHT_LAYERS.size(), TerrainLayerWeights.COUNT)
	expect_eq(TerrainLabLayerModel.WEIGHT_SWATCHES.size(), TerrainLayerWeights.COUNT)
	for l: StringName in TerrainLabLayerModel.WEIGHT_LAYERS:
		expect(TerrainLabLayerModel.ORDER.has(l), "%s in ORDER" % l)
		expect(TerrainLabLayerModel.TEXTURED.has(l), "%s textured" % l)
	var o: TerrainOutput = TerrainOutput.new()
	o.height = TerrainGrid.create(5, 5, 10.0, -50.0)
	o.sediment = TerrainGrid.create(5, 5, 10.0, 5.0)
	var m: TerrainLabLayerModel = TerrainLabLayerModel.new()
	var centre: int = o.height.index(2, 2)
	var mud: PackedColorArray = m.cell_colors(&"weight_mud", o)
	var rock: PackedColorArray = m.cell_colors(&"weight_rock", o)
	expect(mud[centre].a > 0.0, "deep flat sediment is mud")
	expect_eq(rock[centre].a, 0.0)
	# Bare, steep ground: rock and cliff rock take over from mud.
	for j: int in 5:
		for i: int in 5:
			o.height.set_cell(i, j, 40.0 * i)
			o.sediment.set_cell(i, j, 0.0)
	var steep_mud: PackedColorArray = m.cell_colors(&"weight_mud", o)
	var cliff: PackedColorArray = m.cell_colors(&"weight_cliff", o)
	expect(steep_mud[centre].a < mud[centre].a, "mud gives way")
	expect(cliff[centre].a > 0.0, "cliff rock shows on a steep face")
	var w: PackedFloat32Array = TerrainLabLayerModel.layer_weights(o)
	var sum: float = 0.0
	for k: int in TerrainLayerWeights.COUNT:
		sum += w[centre * TerrainLayerWeights.COUNT + k]
	expect_near(sum, 1.0, 0.001)


func test_shallow_layer_marks_the_band_and_the_largest_bank() -> void:
	expect(TerrainLabLayerModel.ORDER.has(TerrainLabLayerModel.SHALLOW), "shallow in ORDER")
	expect(TerrainLabLayerModel.TEXTURED.has(TerrainLabLayerModel.SHALLOW), "shallow is textured")
	var o: TerrainOutput = TerrainOutput.new()
	o.height = TerrainGrid.create(6, 3, 10.0, -200.0)
	for j: int in 3:
		for i: int in 3:
			o.height.set_cell(i, j, -10.0)
	o.height.set_cell(5, 0, -10.0)
	var cols: PackedColorArray = TerrainLabLayerModel.new().cell_colors(TerrainLabLayerModel.SHALLOW, o)
	expect(cols[o.height.index(1, 1)].a > 0.0, "bank cell drawn")
	expect(cols[o.height.index(4, 1)].a == 0.0, "deep cell clear")
	expect(cols[o.height.index(5, 0)].a > 0.0, "small patch drawn")
	expect(cols[o.height.index(1, 1)] != cols[o.height.index(5, 0)], "largest bank differs from the rest")


## A two-junction network on the synthetic output: a live trunk line with two markers and a dead field line with a
## break 5 m along it, plus one external source.
func _with_network(o: TerrainOutput) -> TerrainOutput:
	var rec: NetworkRecord = NetworkRecord.new()
	for spec: Array in [[0, NetworkJunction.Size.TRUNK, Vector3(-20.0, -100.0, 0.0)], [1, NetworkJunction.Size.FIELD, Vector3(10.0, -60.0, 0.0)]]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = spec[0] as int
		j.size = spec[1] as NetworkJunction.Size
		j.position = spec[2] as Vector3
		rec.junctions.append(j)
	var a: NetworkLine = NetworkLine.new()
	a.id = 0
	a.gauge = 2
	a.from_junction = 0
	a.to_junction = 1
	a.polyline = PackedVector3Array([Vector3(-20.0, -100.0, 0.0), Vector3(10.0, -60.0, 0.0)])
	a.markers = PackedVector3Array([Vector3(-10.0, -90.0, 0.0), Vector3(0.0, -70.0, 0.0)])
	var b: NetworkLine = NetworkLine.new()
	b.id = 1
	b.gauge = 1
	b.from_junction = 1
	b.live = false
	b.break_at_m = 5.0
	b.polyline = PackedVector3Array([Vector3(10.0, -60.0, 0.0), Vector3(10.0, -60.0, 10.0)])
	rec.lines.append_array([a, b])
	var s: NetworkSource = NetworkSource.new()
	s.position = Vector3(-20.0, -100.0, -15.0)
	s.junction_id = 0
	s.strength = 500.0
	rec.sources.append(s)
	o.network = rec
	return o


func test_network_layers_are_line_layers_and_round_trip() -> void:
	for l: StringName in [TerrainLabLayerModel.NETWORK, TerrainLabLayerModel.ROUTE_MARKERS]:
		expect(TerrainLabLayerModel.ORDER.has(l), "%s in ORDER" % l)
		expect(not TerrainLabLayerModel.TEXTURED.has(l), "%s is line geometry" % l)
	var a: TerrainLabLayerModel = TerrainLabLayerModel.new()
	a.set_on(TerrainLabLayerModel.NETWORK, true)
	var b: TerrainLabLayerModel = TerrainLabLayerModel.new()
	b.from_dict(a.to_dict())
	expect(b.is_on(TerrainLabLayerModel.NETWORK))
	expect(not b.is_on(TerrainLabLayerModel.ROUTE_MARKERS))


func test_network_rows_carry_gauge_state_and_break() -> void:
	var m: TerrainLabLayerModel = TerrainLabLayerModel.new()
	var o: TerrainOutput = _with_network(_out())
	var rows: Array[Dictionary] = m.network_lines(o)
	expect_eq(rows.size(), 2)
	expect_eq(rows[0]["gauge"], 2)
	expect_near(rows[0]["length"] as float, 50.0, 0.001)
	expect_eq(rows[0]["color"], TerrainLabLayerModel.line_color(2, true))
	expect(not rows[0].has("break_pos"), "a whole line has no break")
	expect_eq(rows[1]["color"], Palette.main().color(TerrainLabLayerModel.DEAD_SWATCH))
	expect((rows[1]["break_pos"] as Vector3).is_equal_approx(Vector3(10.0, -60.0, 5.0)), "break 5 m along the line")
	expect(TerrainLabLayerModel.line_color(1, true) != TerrainLabLayerModel.line_color(3, true), "gauges differ in colour")
	expect((rows[0]["width"] as float) > (rows[1]["width"] as float), "a trunk line is drawn wider than a field line")
	var verts: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	TerrainLabLayerModel.add_ribbon(verts, cols, rows[1]["points"] as PackedVector3Array, 4.0, 1.0, Color.WHITE)
	expect_eq(verts.size(), 6, "one quad per segment")
	expect_near(verts[0].y, -59.0, 0.001, "lifted off the line")
	expect_near(absf(verts[0].x - 10.0), 2.0, 0.001, "half the width to each side")
	TerrainLabLayerModel.add_disc(verts, cols, Vector3.ZERO, 5.0, 0.0, Color.WHITE, 8)
	expect_eq(verts.size(), 6 + 24)
	expect_eq(cols.size(), verts.size())
	var js: Array[Dictionary] = m.network_junctions(o)
	expect_eq(js.size(), 2)
	expect((js[0]["radius"] as float) > (js[1]["radius"] as float), "a trunk junction's footprint is the larger")
	expect_eq(m.network_sources(o).size(), 1)
	var marks: Array[Dictionary] = m.route_markers(o)
	expect_eq(marks.size(), 2)
	expect(marks[0]["live"] as bool)
	expect(m.network_lines(_out()).is_empty() and m.route_markers(_out()).is_empty(), "no network, no rows")


func test_readout_names_the_nearest_line_or_junction() -> void:
	var o: TerrainOutput = _with_network(_out())
	var at_junction: Dictionary = TerrainLabHoverModel.nearest_network(o, 12.0, 1.0)
	expect_eq(at_junction["kind"], &"junction")
	expect_eq(at_junction["id"], 1)
	var far: TerrainOutput = _with_network(_out())
	far.network.junctions.clear()
	var on_line: Dictionary = TerrainLabHoverModel.nearest_network(far, -5.0, 3.0)
	expect_eq(on_line["kind"], &"line")
	expect_eq(on_line["id"], 0)
	expect_near(on_line["distance"] as float, 3.0, 0.001)
	expect(TerrainLabHoverModel.nearest_network(far, -5.0, 200.0).is_empty(), "nothing within reach")
	expect(TerrainLabHoverModel.nearest_network(_out(), 0.0, 0.0).is_empty(), "no network")
	var text: String = TerrainLabHoverModel.describe(TerrainLabHoverModel.read(far, -5.0, 3.0))
	expect(text.contains("trunk line 0, live"), text)


func test_formations_layer_draws_each_guide_on_the_ground_with_ticks_to_its_foot() -> void:
	var m: TerrainLabLayerModel = TerrainLabLayerModel.new()
	expect(TerrainLabLayerModel.ORDER.has(TerrainLabLayerModel.FORMATIONS), "a layer")
	expect(not TerrainLabLayerModel.TEXTURED.has(TerrainLabLayerModel.FORMATIONS), "drawn as geometry")
	var g: TerrainGrid = TerrainGrid.create(40, 30, 10.0)
	for j: int in g.nz:
		for i: int in g.nx:
			g.set_cell(i, j, -100.0 - 50.0 * smoothstep(-20.0, 20.0, g.z_of(j)))
	var o: TerrainOutput = TerrainOutput.new()
	o.height = g
	o.formations = RockFormations.find(g, [], {}, {}, RockFormationRules.new(), 3).formations
	expect(not o.formations.is_empty(), "the scarp has a formation")
	var rows: Array[Dictionary] = m.formation_rows(o, g)
	expect_eq(rows.size(), o.formations.size(), "one row per formation")
	if rows.is_empty():
		return
	var pts: PackedVector3Array = rows[0]["points"] as PackedVector3Array
	expect_eq(pts.size(), o.formations[0].size(), "a point per guide sample")
	expect(absf(pts[pts.size() / 2].y - g.sample(pts[pts.size() / 2].x, pts[pts.size() / 2].z)) < 1.0e-3, "on the ground")
	var ticks: PackedVector3Array = rows[0]["ticks"] as PackedVector3Array
	expect(ticks.size() >= 2 and ticks.size() % 2 == 0, "ticks come in pairs")
	expect(ticks[1].y < ticks[0].y, "a tick runs down to the foot")
	expect(m.formation_rows(null, g).is_empty(), "no output, no rows")
