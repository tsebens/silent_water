extends TestCase
## ShallowRemap: the monotone lift after erosion and the share gate, on synthetic grids and on real seeds.

const N: int = 40


## A grid whose height rises linearly with index from [param lo] to [param hi] (cells in index order).
func _ramp(lo: float, hi: float) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(N, N, 10.0)
	var n: int = g.size()
	for k: int in range(n):
		g.data[k] = lo + (hi - lo) * float(k) / float(n - 1)
	return g


func test_remap_is_monotone_and_lifts_the_share() -> void:
	var g: TerrainGrid = _ramp(-300.0, -20.0)
	var r: ShallowRemap.Result = ShallowRemap.run(_ramp(-300.0, -62.0), ShallowRules.new())
	expect(r.applied, "a map under target is remapped")
	expect(r.ok, "gate passes after the remap")
	expect(r.share_after >= 0.07, "share reached the target, got %f" % r.share_after)
	var src: TerrainGrid = _ramp(-300.0, -62.0)
	for k: int in range(1, src.size()):
		expect(r.height.data[k] >= r.height.data[k - 1], "no overshoot at cell %d" % k)
	expect(r.height.data[src.size() - 1] <= -4.99 and r.height.data[src.size() - 1] >= -5.01, "shallowest point maps to 5 m")
	expect(r.max_slope_factor > 0.0 and r.min_slope_factor >= 0.0, "slope factors reported")
	expect(g.size() > 0, "grid built")


func test_deeper_than_the_lifted_band_is_bit_identical() -> void:
	var src: TerrainGrid = _ramp(-300.0, -62.0)
	var rules: ShallowRules = ShallowRules.new()
	var r: ShallowRemap.Result = ShallowRemap.run(src, rules)
	var sorted: PackedFloat32Array = src.data.duplicate()
	sorted.sort()
	var h_q: float = sorted[src.size() - ceili(rules.target_share * src.size())]
	var x0: float = h_q - rules.fade_m
	var checked: int = 0
	for k: int in range(src.size()):
		if src.data[k] <= x0:
			checked += 1
			expect_eq(r.height.data[k], src.data[k], "cell %d unchanged" % k)
	expect(checked > 100, "a wide deep range was checked")
	expect_eq(r.height.data.size(), src.data.size())
	expect(src.data[0] == -300.0, "input is not modified")


func test_a_map_at_or_over_target_is_unchanged() -> void:
	var src: TerrainGrid = _ramp(-300.0, -2.0)
	var share: float = ShallowRemap.share_within(src, 50.0)
	expect(share >= 0.07, "fixture is over target")
	var r: ShallowRemap.Result = ShallowRemap.run(src, ShallowRules.new())
	expect(not r.applied, "not applied")
	expect_eq(r.height.data, src.data)
	expect(r.ok, "gate passes")


func test_ties_are_deterministic() -> void:
	var src: TerrainGrid = TerrainGrid.create(N, N, 10.0)
	for k: int in range(src.size()):
		src.data[k] = -200.0 - float(k % 7) * 10.0 if k % 3 != 0 else -80.0
	src.data[5] = -70.0
	var a: ShallowRemap.Result = ShallowRemap.run(src, ShallowRules.new())
	var b: ShallowRemap.Result = ShallowRemap.run(src, ShallowRules.new())
	expect_eq(a.height.data, b.height.data, "same inputs, same output")
	expect(a.applied, "applied with ties")
	for k: int in range(src.size()):
		if src.data[k] == -80.0:
			expect_eq(a.height.data[k], a.height.data[0], "tied heights map to one value")
			break


func test_gate_rejects_a_map_that_stays_under() -> void:
	var rules: ShallowRules = ShallowRules.new()
	rules.target_share = 0.02
	rules.min_share = 0.07
	var r: ShallowRemap.Result = ShallowRemap.run(_ramp(-300.0, -62.0), rules)
	expect(not r.ok, "rejected")
	expect_eq(r.reasons.size(), 1)
	expect(r.reasons[0].contains("shallow share"), "reason names the share, got %s" % r.reasons)


func test_gate_passes_at_or_over_the_minimum() -> void:
	var r: ShallowRemap.Result = ShallowRemap.run(_ramp(-300.0, -62.0), ShallowRules.new())
	expect(r.ok and r.reasons.is_empty(), "passes with no reasons")


func _check_seed(preset: MapPreset, stations: StationList, rules: TerrainRules, seed_value: int, min_share: float = 0.07) -> bool:
	var out: TerrainOutput = TerrainGenerator.generate(preset, stations, rules, seed_value, null, false)
	if not out.ok:
		expect(out.stopped_at != &"shallow" or not "; ".join(out.reasons).contains("shallow share"),
				"seed %d never fails the share gate" % seed_value)
		return false
	expect(ShallowRemap.share_within(out.height, 50.0) >= min_share, "seed %d has %.0f %% within 50 m" % [seed_value, min_share * 100.0])
	var deepest: float = 0.0
	for v: float in out.height.data:
		deepest = minf(deepest, v)
	expect(deepest >= preset.depth_deep and deepest < preset.depth_shallow - 100.0, "seed %d keeps its deep ground" % seed_value)
	return true


func test_default_seed_reaches_the_share() -> void:
	# The dive grows its shallows (#2311) and does not remap; its gate asks for the rules' minimum share.
	var rules: TerrainRules = DiveTerrain.dive_rules(DiveTerrain.DEFAULT_SEED)
	expect(_check_seed(DiveTerrain.preset(), DiveTerrain.stations(), rules, DiveTerrain.DEFAULT_SEED, rules.shallow.min_share),
			"the default seed is viable")


func test_five_viable_seeds_reach_the_share() -> void:
	var rules: TerrainRules = TerrainRules.new()
	rules.gate.min_station_share = 0.4
	rules.landform.bank_count = Vector2i(0, 0)
	rules.shallow.max_slope_factor = 3.0
	var stations: StationList = load("res://src/terrain/placeholder_stations.tres")
	var viable: int = 0
	for seed_value: int in range(1, 60):
		if _check_seed(MapPreset.new(), stations, rules, seed_value):
			viable += 1
			if viable >= 5:
				break
	expect(viable >= 5, "five viable seeds, got %d" % viable)


func test_generator_runs_the_shallow_stage_after_erosion_before_features() -> void:
	var out: TerrainOutput = TerrainGenerator.generate(DiveTerrain.preset(), DiveTerrain.stations(), DiveTerrain.dive_rules(DiveTerrain.DEFAULT_SEED),
			DiveTerrain.DEFAULT_SEED, null, false)
	var order: Array = out.timings_ms.keys()
	var ie: int = order.find(&"erosion")
	var is_: int = order.find(&"shallow")
	expect(ie >= 0 and is_ == ie + 1, "shallow follows erosion")
	for later: StringName in [&"features", &"landform_classes", &"biomes", &"territory", &"placement"]:
		expect(order.find(later) > is_, "%s runs after shallow" % later)
