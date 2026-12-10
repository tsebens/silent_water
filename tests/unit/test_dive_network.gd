extends TestCase
## The dive runs the network stage behind DiveTerrain.with_network and sets up a NetworkSystem from it.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var _saved: bool = true


func before_each() -> void:
	_saved = DiveTerrain.with_network


func after_each() -> void:
	DiveTerrain.with_network = _saved


func test_stage_runs_and_is_deterministic() -> void:
	DiveTerrain.with_network = true
	var out: TerrainOutput = DiveTerrain.output(DiveTerrain.DEFAULT_SEED)
	expect(out != null and out.network != null, "network present for the default seed")
	var again: TerrainOutput = TerrainGenerator.generate(DiveTerrain.preset(), DiveTerrain.stations(), DiveTerrain.dive_rules(DiveTerrain.DEFAULT_SEED), DiveTerrain.DEFAULT_SEED)
	expect_eq(again.network.digest(), out.network.digest(), "same seed, same digest")


func test_game_sets_up_network_system() -> void:
	DiveTerrain.with_network = true
	var game: Game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	var nets: Array[Node] = game.get_tree().get_nodes_in_group(NetworkSystem.GROUP)
	expect_eq(nets.size(), 1, "one NetworkSystem")
	if nets.size() == 1:
		var net: NetworkSystem = nets[0] as NetworkSystem
		var rec: NetworkRecord = DiveTerrain.output(game.site_seed).network
		expect_eq(net.graph.subnetwork_count() > 0, true, "graph built")
		expect_eq(net.line_ids().size() > 0, true, "breakers from the record")
		expect(not rec.site_junctions.is_empty(), "sites mapped to junctions")
		for id: Variant in rec.site_junctions:
			expect(net.graph.subnetwork_of_site(id) >= 0, "site %s attached" % id)
			net.site_is_powered(id)
	game.free()


func test_switch_off_runs_no_stage() -> void:
	DiveTerrain.with_network = false
	var out: TerrainOutput = DiveTerrain.output(DiveTerrain.DEFAULT_SEED)
	expect(out != null and out.network == null, "no network when off")
	var game: Game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	expect_eq(game.get_tree().get_nodes_in_group(NetworkSystem.GROUP).size(), 0, "no NetworkSystem")
	game.free()


## A power plant in the dive (#2363): on a levelled pad, so its whole model stands on flat ground; powered and lit,
## with its line's cable plugged into its gland.
func test_plant_stands_on_its_pad_powered_and_wired() -> void:
	DiveTerrain.with_network = true
	var game: Game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	var out: TerrainOutput = DiveTerrain.output(game.site_seed)
	var plant: NetworkJunction = null
	for j: NetworkJunction in out.network.junctions:
		if j.size == NetworkJunction.Size.PLANT:
			plant = j
			break
	expect(plant != null, "the dive has a plant")
	var site: NetworkSite = null
	for n: Node in game.find_children("*", "NetworkSite", true, false):
		site = n as NetworkSite
	expect(site != null, "the dive builds its network site")
	if plant != null and site != null:
		var v: JunctionVault = site.vault(plant.id)
		# Detail tiles are built only near the player: build the plant's here.
		var preset: MapPreset = DiveTerrain.preset()
		var stations: StationList = DiveTerrain.stations()
		var rules: TerrainRules = DiveTerrain.dive_rules(game.site_seed)
		var ctx: TerrainDetailTile.Context = TerrainDetailTile.prepare(out, stations, preset, rules)
		var span: float = preset.tile_cells * preset.detail_cell_m
		var counts: Vector2i = TerrainDetailTile.tile_counts(preset)
		var tiles: Dictionary = {}
		var level: float = NAN
		var worst: float = 0.0
		for k: int in range(16):
			var a: float = TAU * k / 16.0
			for r: float in [0.0, 6.0, 12.0, 15.0]:
				var x: float = plant.position.x + sin(a) * r
				var z: float = plant.position.z + cos(a) * r
				var tx: int = clampi(int(floor((x + preset.width_m / 2.0) / span)), 0, counts.x - 1)
				var tz: int = clampi(int(floor((z + preset.length_m / 2.0) / span)), 0, counts.y - 1)
				if not tiles.has(Vector2i(tx, tz)):
					tiles[Vector2i(tx, tz)] = TerrainDetailTile.build(out, stations, preset, rules, tx, tz, game.site_seed, ctx)
				var t: TerrainDetailTile.Tile = tiles[Vector2i(tx, tz)]
				var i: int = clampi(roundi((x - t.origin.x) / t.cell_m), 0, t.n - 1)
				var j: int = clampi(roundi((z - t.origin.y) / t.cell_m), 0, t.n - 1)
				var h: float = t.get_height(i, j)
				if is_nan(level):
					level = h
				worst = maxf(worst, absf(h - level))
		expect(worst < 0.25, "the plant's pad is level: %.2f m off" % worst)
		var net: NetworkSystem = game.get_tree().get_first_node_in_group(NetworkSystem.GROUP) as NetworkSystem
		expect(net.graph.junction_power(plant.id) > 0.0, "the plant has power")
		expect(v.lamp != null and v.lamp.lit, "its lamp is lit")
		var lid: int = plant.line_ids[0]
		var tip: Vector3 = v.global_transform * GlandTable.exit_of(NetworkJunction.Size.PLANT, plant.gland_ids[0])
		var pts: PackedVector3Array = site.cable_points(lid)
		var flat: Vector2 = Vector2(tip.x, tip.z)
		var near: float = minf(Vector2(pts[0].x, pts[0].z).distance_to(flat),
				Vector2(pts[pts.size() - 1].x, pts[pts.size() - 1].z).distance_to(flat))
		expect(near < 0.5, "the cable ends in the plant's gland (plan): %.2f m off" % near)
	game.free()
