extends TestCase
## The pre-dive loading screen: stage names, a monotonic bar over a scripted job, and freeing on start_ready (#1808).


func test_bar_moves_monotonically_from_zero_to_one_over_a_scripted_job() -> void:
	var screen: LoadingScreen = LoadingScreen.new()
	runner.add_child(screen)
	expect_eq(screen.progress, 0.0)
	var last: float = 0.0
	var total: float = 0.0
	for s: StringName in TerrainJob.STAGES:
		total += float(TerrainJob.WEIGHTS.get(s, TerrainJob.CHEAP_WEIGHT))
	var spent: float = 0.0
	var names: Dictionary = {}
	for s: StringName in TerrainJob.STAGES:
		spent += float(TerrainJob.WEIGHTS.get(s, TerrainJob.CHEAP_WEIGHT))
		screen.update(s, LoadingScreen.generation_fraction(spent / total))
		names[screen.stage_text()] = true
		expect(screen.progress >= last, "bar went back at %s" % s)
		last = screen.progress
	expect_near(last, LoadingScreen.GENERATION_SHARE, 0.0001, "generation fills its share")
	screen.update(&"placing", LoadingScreen.GENERATION_SHARE)
	for done: int in range(0, 9):
		screen.update(&"detail", LoadingScreen.detail_fraction(done, 8))
		expect(screen.progress >= last, "bar went back in detail")
		last = screen.progress
	expect_near(last, 1.0, 0.0001, "detail ends at 1")
	expect_eq(screen.stage_text(), "Building the seabed near the start")
	expect(names.size() >= 5, "stage names change over the run")
	screen.free()


func test_bar_never_goes_backwards() -> void:
	var screen: LoadingScreen = LoadingScreen.new()
	runner.add_child(screen)
	screen.update(&"erosion", 0.4)
	screen.update(&"features", 0.2)
	expect_eq(screen.progress, 0.4)
	screen.free()


func test_frees_itself_on_start_ready() -> void:
	var site: TerrainSite = TerrainSite.new()
	runner.add_child(site)
	var screen: LoadingScreen = LoadingScreen.new()
	runner.add_child(screen)
	screen.attach(site)
	site.start_ready.emit()
	expect(screen.is_queued_for_deletion(), "screen frees on start_ready")
	expect_eq(screen.progress, 1.0)
	site.free()
	screen.free()
