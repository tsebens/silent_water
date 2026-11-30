extends TestCase
## The host's terrain seed reaches clients: a differing seed rebuilds the site; the same seed leaves it alone.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var game: Game


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	(game.get_node("SubController") as SubController).enabled = false
	runner.add_child(game)


func after_each() -> void:
	game.free()


func test_same_seed_keeps_site() -> void:
	var out: TerrainOutput = game.site.output
	game.apply_site_seed(game.site_seed)
	expect(game.site.output == out, "same seed must not rebuild")


func test_different_seed_rebuilds_site() -> void:
	var other: int = game.site_seed + 1
	game.apply_site_seed(other)
	expect_eq(game.site_seed, other)
	expect(game.site.output == DiveTerrain.output(other), "site built from the host's seed")
	var sub: SubController = game.get_node("SubController") as SubController
	expect_eq(sub.model.position, sub.start_position)
