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
