extends TestCase
## A Game started on the async path generates on a worker and builds its site only when the job is done (#1808).

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")
## The longest main-thread step of a headless start-up, in ms. Generous for slow CI; a synchronous generate (seconds)
## would break it.
const FRAME_BUDGET_MS: int = 1500
const TEST_SEED: int = 7741

var game: Game


func after_each() -> void:
	if game != null:
		game.free()
		game = null
	StartupTimings.reset()


func _start() -> void:
	StartupTimings.reset()
	game = GAME_SCENE.instantiate() as Game
	game.async_start = true
	(game.get_node("SubController") as SubController).enabled = false
	game.site_seed = TEST_SEED
	runner.add_child(game)


func _run_to_ready() -> void:
	var guard: int = 0
	while not game._placeable and guard < 20000:
		game._process(0.016)
		OS.delay_msec(2)
		guard += 1


func test_async_start_does_not_generate_on_the_main_thread() -> void:
	var before: int = DiveTerrain.sync_generations
	_start()
	expect(game.site.output == null, "site is not built before the job completes")
	expect_eq(game.get_node("SubController").start_position, Vector3.ZERO)
	_run_to_ready()
	expect_eq(DiveTerrain.sync_generations, before, "the generator never ran on the main thread")
	expect(game.site.output != null, "site built after the job")
	expect(game.get_node("SubController").start_position != Vector3.ZERO, "sub start set after the job")
	var apex: ApexMonster = game.get_node("World/Apex") as ApexMonster
	expect(apex.site == game.site, "apex bound to the site after the job")


func test_peer_is_not_placed_until_start_ready() -> void:
	_start()
	expect(not game._placeable, "not placeable while generating")
	var fired: Array[bool] = [false]
	game.start_ready.connect(func() -> void: fired[0] = true)
	_run_to_ready()
	expect(fired[0], "start_ready emitted")
	expect(game._loading == null, "loading screen released")


func test_longest_main_thread_step_stays_under_budget() -> void:
	_start()
	_run_to_ready()
	var longest: int = StartupTimings.longest_step_ms()
	print("[test] longest start-up step %d ms" % longest)
	expect(longest < FRAME_BUDGET_MS, "longest step %d ms over budget %d" % [longest, FRAME_BUDGET_MS])
