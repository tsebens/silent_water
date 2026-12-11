extends TestCase
## Terrain Resources: defaults reproduce tools/terrain_sketch, the placeholder list is valid, save/load
## round-trips, and no class needs an autoload or the scene tree.

const PLACEHOLDER: String = "res://src/terrain/placeholder_stations.tres"


func test_map_preset_defaults() -> void:
	var p: MapPreset = MapPreset.new()
	expect_near(p.width_m, 1700.0)
	expect_near(p.length_m, 2750.0)
	expect_near(p.cell_m, 10.0)
	expect_near(p.detail_cell_m, 2.0)
	expect_near(p.depth_shallow, -60.0)
	expect_near(p.depth_deep, -520.0)
	expect_eq(p.nx(), 171)
	expect_eq(p.nz(), 276)
	expect_eq(p.detail_factor(), 5)
	expect_eq(p.tile_cells, 64)
	expect_eq(p.tile_margin_cells, 4)


func test_rule_defaults() -> void:
	var r: TerrainRules = TerrainRules.new()
	expect_near(r.feature.cliff_drop_m, 30.0)
	expect_near(r.feature.cliff_run_m, 6.0)
	expect_near(r.feature.cliff_climb_m, 5.0)
	expect_near(r.layout.start_shallowest_frac, 0.03)
	expect_near(r.layout.apex_deepest_frac, 0.05)
	expect_near(r.layout.volume_frac, 0.19)
	expect_near(r.layout.min_passage_m, 60.0)
	expect_near(r.gate.min_station_share, 0.6)
	expect_near(r.gate.candidate_edge_margin_m, 220.0)
	expect_near(r.gate.min_separation_m, 350.0)
	expect_near(r.gate.max_nearest_m, 1100.0)
	expect_near(r.gate.min_spread, 0.5)
	expect_eq(r.gate.placement_tries, 12)
	expect_eq(r.erosion.incise_iterations, 6)
	expect_near(r.erosion.incise_k, 0.018)
	expect_eq(r.erosion.sediment_iterations, 10)
	expect_near(r.erosion.sediment_capacity_k, 0.25)
	expect_eq(r.erosion.mudflat_iterations, 18)
	expect_near(r.erosion.talus_deg, 38.0)
	expect_near(r.landform.scarp_blend_m, 45.0)
	expect_near(r.landform.chasm_half_width_m.x, 90.0)
	expect_eq(r.landform.pit_count, Vector2i(2, 4))
	expect_near(r.feature.vent_spacing_m, 220.0)


func test_placeholder_list_loads_and_is_valid() -> void:
	var list: StationList = load(PLACEHOLDER) as StationList
	expect(list != null, "placeholder list loads")
	if list == null:
		return
	expect_eq(list.stations.size(), 8)
	expect_eq(list.problems().size(), 0, str(list.problems()))
	for s: StationEntry in list.stations:
		expect(s.depth_band.x <= s.depth_band.y, "%s band ordered" % s.id)
		expect(s.depth_band.x >= -520.0 and s.depth_band.y <= -60.0, "%s band inside the preset range" % s.id)
	expect_eq(list.stations[0].id, &"station_a")
	expect_eq(list.stations[0].attractors[0].feature, &"chasm")
	expect_near(list.stations[0].attractors[0].max_m, -1.0)  # a pull, not a requirement (#2311)
	expect(list.stations[1].attractors.is_empty(), "station_b has none")
	expect_eq(list.stations[7].attractors[0].feature, &"vent")


func test_invalid_entries_are_reported() -> void:
	var list: StationList = StationList.new()
	var bad: StationEntry = StationEntry.new()
	bad.id = &"x"
	bad.depth_band = Vector2(-100.0, -300.0)
	list.stations.append(bad)
	expect(list.problems().size() > 0, "reversed band reported")


func test_round_trip() -> void:
	var list: StationList = load(PLACEHOLDER) as StationList
	var path: String = "user://terrain_roundtrip_test.tres"
	expect_eq(ResourceSaver.save(list, path), OK)
	var back: StationList = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as StationList
	expect(back != null, "reloads")
	expect_eq(back.stations.size(), list.stations.size())
	expect_eq(back.stations[4].id, list.stations[4].id)
	expect_eq(back.stations[4].attractors[0].feature, &"cliff")
	expect_near(back.stations[4].attractors[0].weight, 0.5)

	var rules: TerrainRules = TerrainRules.new()
	rules.gate.min_station_share = 0.8
	rules.feature.cliff_drop_m = 42.0
	var rpath: String = "user://terrain_rules_roundtrip_test.tres"
	expect_eq(ResourceSaver.save(rules, rpath), OK)
	var rback: TerrainRules = ResourceLoader.load(rpath, "", ResourceLoader.CACHE_MODE_IGNORE) as TerrainRules
	expect_near(rback.gate.min_station_share, 0.8)
	expect_near(rback.feature.cliff_drop_m, 42.0)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(rpath)


func test_classes_instantiate_headless() -> void:
	var made: Array = [MapPreset.new(), FeatureAttractor.new(), StationEntry.new(), StationList.new(),
		TerrainRules.new(), LandformRules.new(), ErosionRules.new(), FeatureRules.new(), LayoutRules.new(),
		GateRules.new(), TerrainGrid.new(), TerrainNoise.new(1), BoxBlur.new()]
	for o: Variant in made:
		expect(o != null)
	var forbidden: PackedStringArray = ["get_node", "get_tree", "Engine.get_singleton", "Palette", "Net.", "preload("]
	for f: String in DirAccess.get_files_at("res://src/terrain"):
		if not f.ends_with(".gd"):
			continue
		# The site, its tiles and the terrain material are scene code (nodes, palette, materials); the generator is not.
		if f == "terrain_site.gd" or f == "terrain_tile.gd" or f == "terrain_material.gd":
			continue
		var src: String = FileAccess.get_file_as_string("res://src/terrain/" + f)
		for token: String in forbidden:
			expect(not src.contains(token), "%s uses %s" % [f, token])
