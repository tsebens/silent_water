extends TestCase
## The sunlit and twilight bands are populated and meet their census targets (#1741, concept #1722). The default seed's
## banks are a thin sliver, so the sunlit reef targets are guarded on seeds 11 and 17, which have real banks; the
## twilight targets are guarded on all three.

const SEEDS: Array[int] = [31, 11, 17]
const SUNLIT_SEEDS: Array[int] = [11, 17]


func _report(seed_value: int) -> String:
	var out: TerrainOutput = DiveTerrain.output(seed_value)
	if out == null:
		return ""
	var bands: DepthBands = load("res://assets/biota/depth_bands.tres") as DepthBands
	var registry: DecorationRegistry = DecorationRegistry.load_dir()
	var samples: Array[Census.Sample] = []
	for p: Vector2 in Census.sample_points(out, 1400.0, 60.0, 5.0):
		if -out.height.sample(p.x, p.y) >= 100.0:
			continue
		samples.append(Census.sample(out, registry, bands, p, 100.0))
	var targets: ViewTargets = load(ViewTargets.DEFAULT_PATH) as ViewTargets
	return Census.report(samples, targets)


func _check(seed_value: int, band: String) -> void:
	var report: String = _report(seed_value)
	expect(report != "", "seed %d generates" % seed_value)
	var seen: bool = false
	for line: String in report.split("\n"):
		if line.contains("%s /" % band) and line.contains("mean"):
			seen = true
			expect(line.contains("MET") and not line.contains("MISSED"), "seed %d: %s" % [seed_value, line.strip_edges()])
	expect(seen, "seed %d has %s ground sampled" % [seed_value, band])


func test_twilight_targets_are_met() -> void:
	for s: int in SEEDS:
		_check(s, "twilight")


func test_sunlit_targets_are_met_on_banks() -> void:
	for s: int in SUNLIT_SEEDS:
		_check(s, "sunlit")
