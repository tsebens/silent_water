extends TestCase
## The dim and dark bands are populated on the default dive seed: no sample point from 100 m to the floor is empty of life,
## and the census meets the dim and dark targets (#1740, concept #1722).


func _samples() -> Array[Census.Sample]:
	var out: TerrainOutput = DiveTerrain.output(DiveTerrain.DEFAULT_SEED)
	var samples: Array[Census.Sample] = []
	if out == null:
		return samples
	var bands: DepthBands = load("res://assets/biota/depth_bands.tres") as DepthBands
	var registry: DecorationRegistry = DecorationRegistry.load_dir()
	for p: Vector2 in Census.sample_points(out, 700.0, 150.0, 100.0):
		samples.append(Census.sample(out, registry, bands, p, 100.0))
	return samples


func test_no_deep_band_is_empty_of_life() -> void:
	var samples: Array[Census.Sample] = _samples()
	expect(not samples.is_empty(), "the default seed has ground below 100 m")
	var seen: Dictionary = {}
	for s: Census.Sample in samples:
		seen[s.band] = true
		var life: int = 0
		for n: Variant in s.props.values():
			life += int(n)
		for n: Variant in s.groups.values():
			life += int(n)
		expect(life > 0, "life in view at %s, %.0f m (%s)" % [s.point, s.depth_m, s.band])
	expect(seen.has(&"dim") and seen.has(&"dark"), "both dim and dark ground is sampled")


func test_dim_and_dark_targets_are_met() -> void:
	var targets: ViewTargets = load(ViewTargets.DEFAULT_PATH) as ViewTargets
	var report: String = Census.report(_samples(), targets)
	for line: String in report.split("\n"):
		if (line.contains("dim /") or line.contains("dark /")):
			expect(line.contains("MET") and not line.contains("MISSED"), line.strip_edges())
