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
