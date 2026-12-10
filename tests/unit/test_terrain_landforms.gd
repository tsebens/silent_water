extends TestCase
## TerrainLandforms and TerrainEarlyGate. Neither touches the scene tree or an autoload.

const PLACEHOLDER: String = "res://src/terrain/placeholder_stations.tres"


func _stations() -> StationList:
	return load(PLACEHOLDER) as StationList


func _entry(id: StringName, band: Vector2, footprint: float = 20.0, relief: float = 8.0) -> StationEntry:
	var e: StationEntry = StationEntry.new()
	e.id = id
	e.depth_band = band
	e.footprint_m = footprint
	e.max_relief_m = relief
	return e


func _list(entries: Array[StationEntry]) -> StationList:
	var l: StationList = StationList.new()
	l.stations = entries
	return l


func test_interval_stabbing_matches_prototype() -> void:
	# Prototype (tools/terrain_sketch, terrace_bands on stations_example.json): three flats; the deep flat moved with the bands in #1728.
	var bands: Array[Vector2] = TerrainLandforms.terrace_bands(_stations(), MapPreset.new())
	var expected: Array[Vector2] = [Vector2(-409, -406), Vector2(-232, -208), Vector2(-104, -86)]
	expect_eq(bands.size(), expected.size(), "number of flats")
	for k: int in range(mini(bands.size(), expected.size())):
		expect_near(bands[k].x, expected[k].x, 0.01, "flat %d deep end" % k)
		expect_near(bands[k].y, expected[k].y, 0.01, "flat %d shallow end" % k)


func test_stabbing_serves_every_band() -> void:
	var l: StationList = _list([_entry(&"a", Vector2(-300, -100)), _entry(&"b", Vector2(-200, -50)),
			_entry(&"c", Vector2(-600, -500))])
	var bands: Array[Vector2] = TerrainLandforms.terrace_bands(l, MapPreset.new())
	expect_eq(bands.size(), 2, "two flats serve three overlapping bands")
	for s: StationEntry in l.stations:
		var served: bool = false
		for b: Vector2 in bands:
			if b.x >= s.depth_band.x and b.y <= s.depth_band.y:
				served = true
		expect(served, "%s has a flat in its band" % s.id)


func test_no_stations_gives_three_flats() -> void:
	expect_eq(TerrainLandforms.terrace_bands(StationList.new(), MapPreset.new()).size(), 3)


func test_same_seed_same_heights() -> void:
	var preset: MapPreset = MapPreset.new()
	var rules: TerrainRules = TerrainRules.new()
	var a: TerrainLandforms.Result = TerrainLandforms.build(preset, rules, _stations(), 7)
	var b: TerrainLandforms.Result = TerrainLandforms.build(preset, rules, _stations(), 7)
	expect_eq(a.height.data, b.height.data, "same seed, same inputs")
	expect_eq(a.forms.size(), b.forms.size())
	print("  ", a.log[0])
	expect(a.elapsed_ms < 5000, "landforms took %d ms" % a.elapsed_ms)


func test_different_seeds_differ() -> void:
	var preset: MapPreset = MapPreset.new()
	var rules: TerrainRules = TerrainRules.new()
	var a: TerrainLandforms.Result = TerrainLandforms.build(preset, rules, _stations(), 7)
	var b: TerrainLandforms.Result = TerrainLandforms.build(preset, rules, _stations(), 8)
	var differ: int = 0
	for k: int in range(a.height.data.size()):
		if absf(a.height.data[k] - b.height.data[k]) > 1.0:
			differ += 1
	expect(differ > a.height.data.size() / 4, "seeds 7 and 8 differ in %d cells" % differ)


func test_heights_within_depth_range_and_forms_present() -> void:
	var preset: MapPreset = MapPreset.new()
	var res: TerrainLandforms.Result = TerrainLandforms.build(preset, TerrainRules.new(), _stations(), 3)
	expect_eq(res.height.nx, preset.nx())
	expect_eq(res.height.nz, preset.nz())
	var lo: float = INF
	var hi: float = -INF
	for v: float in res.height.data:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	expect(lo >= preset.depth_deep - 0.01, "lowest %f" % lo)
	for k: int in range(res.height.data.size()):
		if res.bank_mask[k] == 0:
			expect(res.height.data[k] <= preset.depth_shallow + 0.01, "highest outside banks %f" % res.height.data[k])
	expect(hi - lo > 150.0, "relief %f" % (hi - lo))
	var kinds: Dictionary = {}
	for f: TerrainLandforms.Form in res.forms:
		kinds[f.kind] = true
	for k: StringName in [&"scarp", &"seamount", &"bank", &"chasm", &"tributary", &"pit"]:
		expect(kinds.has(k), "a %s was placed" % k)


func test_early_gate_passes_on_generated_terrain() -> void:
	var preset: MapPreset = MapPreset.new()
	var rules: TerrainRules = TerrainRules.new()
	var passed: int = 0
	for seed_value: int in range(1, 6):
		var res: TerrainLandforms.Result = TerrainLandforms.build(preset, rules, _stations(), seed_value)
		var v: TerrainEarlyGate.Verdict = TerrainEarlyGate.check(res.height, preset, rules, _stations())
		if v.ok:
			passed += 1
	expect(passed >= 3, "early gate passed %d of 5 seeds" % passed)


func test_early_gate_on_constructed_grids() -> void:
	var preset: MapPreset = MapPreset.new()
	var rules: TerrainRules = TerrainRules.new()
	var flat: TerrainGrid = TerrainGrid.for_preset(preset, -200.0)
	var ok_list: StationList = _list([_entry(&"a", Vector2(-250, -150))])
	expect(TerrainEarlyGate.check(flat, preset, rules, ok_list).ok, "flat ground in band passes")
	# Wrong depth.
	var deep_list: StationList = _list([_entry(&"a", Vector2(-250, -150)), _entry(&"b", Vector2(-600, -500))])
	var v: TerrainEarlyGate.Verdict = TerrainEarlyGate.check(flat, preset, rules, deep_list)
	expect(not v.ok, "no ground in the second band")
	expect_eq(v.reasons.size(), 1)
	expect(v.reasons[0].begins_with("b:"), v.reasons[0])
	# Rough ground fails on relief but passes with a loose limit.
	var rough: TerrainGrid = TerrainGrid.for_preset(preset, -200.0)
	for k: int in range(rough.data.size()):
		rough.data[k] = -200.0 + (30.0 if (k % 2) == 0 else 0.0)
	var tight: StationList = _list([_entry(&"a", Vector2(-250, -150), 20.0, 8.0)])
	var loose: StationList = _list([_entry(&"a", Vector2(-250, -150), 20.0, 40.0)])
	expect(not TerrainEarlyGate.check(rough, preset, rules, tight).ok, "30 m relief over an 8 m limit")
	expect(TerrainEarlyGate.check(rough, preset, rules, loose).ok, "30 m relief under a 40 m limit")
	# Ground only inside the edge margin does not count.
	var edge: TerrainGrid = TerrainGrid.for_preset(preset, -600.0)
	for i: int in range(edge.nx):
		edge.set_cell(i, 0, -200.0)
	expect(not TerrainEarlyGate.check(edge, preset, rules, ok_list).ok, "ground on the edge row is inside the margin")


func test_stage_needs_no_scene_tree() -> void:
	# Plain RefCounted statics: callable from an EditorScript or a thread, with no node, autoload or tree use.
	var preset: MapPreset = MapPreset.new()
	preset.width_m = 600.0
	preset.length_m = 900.0
	var res: TerrainLandforms.Result = TerrainLandforms.build(preset, TerrainRules.new(), StationList.new(), 1)
	expect_eq(res.height.nx, 61)
	expect_eq(res.height.nz, 91)


func _no_banks() -> TerrainRules:
	var rules: TerrainRules = TerrainRules.new()
	rules.landform.bank_count = Vector2i(0, 0)
	return rules


func test_zero_banks_leaves_other_forms_alone() -> void:
	var preset: MapPreset = MapPreset.new()
	var off: TerrainLandforms.Result = TerrainLandforms.build(preset, _no_banks(), _stations(), 7)
	var off2: TerrainLandforms.Result = TerrainLandforms.build(preset, _no_banks(), _stations(), 7)
	expect_eq(off.height.data, off2.height.data, "deterministic with no banks")
	var on: TerrainLandforms.Result = TerrainLandforms.build(preset, TerrainRules.new(), _stations(), 7)
	var kinds_off: Array[StringName] = []
	for f: TerrainLandforms.Form in off.forms:
		kinds_off.append(f.kind)
		expect(f.kind != &"bank", "no bank form at count 0")
	var others: Array[StringName] = []
	for f: TerrainLandforms.Form in on.forms:
		if f.kind != &"bank":
			others.append(f.kind)
	expect_eq(others, kinds_off, "banks leave the other forms where they were")
	for v: float in off.height.data:
		expect(v <= preset.depth_shallow + 0.01, "clamp intact with no banks")


func test_banks_shallowest_and_clamp_elsewhere() -> void:
	var preset: MapPreset = MapPreset.new()
	for seed_value: int in [1, 2, 3, 4, 5, 7]:
		var res: TerrainLandforms.Result = TerrainLandforms.build(preset, TerrainRules.new(), _stations(), seed_value)
		var banks: int = 0
		for f: TerrainLandforms.Form in res.forms:
			if f.kind == &"bank":
				banks += 1
		expect(banks >= 1 and banks <= 3, "seed %d: %d banks" % [seed_value, banks])
		var hi: float = -INF
		for k: int in range(res.height.data.size()):
			var v: float = res.height.data[k]
			hi = maxf(hi, v)
			if res.bank_mask[k] == 0:
				expect(v <= preset.depth_shallow + 0.01, "seed %d: %f outside a bank" % [seed_value, v])
		expect(hi <= -5.0 and hi >= -50.0, "seed %d: shallowest %f" % [seed_value, hi])


func test_banks_deterministic_and_listed() -> void:
	var preset: MapPreset = MapPreset.new()
	var a: TerrainLandforms.Result = TerrainLandforms.build(preset, TerrainRules.new(), _stations(), 11)
	var b: TerrainLandforms.Result = TerrainLandforms.build(preset, TerrainRules.new(), _stations(), 11)
	var ca: Array[Vector2] = []
	var cb: Array[Vector2] = []
	for f: TerrainLandforms.Form in a.forms:
		if f.kind == &"bank":
			ca.append(f.pts[0])
	for f: TerrainLandforms.Form in b.forms:
		if f.kind == &"bank":
			cb.append(f.pts[0])
	expect(ca.size() >= 1, "bank listed in Result.forms")
	expect_eq(ca, cb, "same seed, same banks")
	expect_eq(a.height.data, b.height.data)


func test_bank_top_flat_and_edge_steeper() -> void:
	var preset: MapPreset = MapPreset.new()
	var res: TerrainLandforms.Result = TerrainLandforms.build(preset, TerrainRules.new(), _stations(), 3)
	var bank: TerrainLandforms.Form = null
	for f: TerrainLandforms.Form in res.forms:
		if f.kind == &"bank":
			bank = f
			break
	expect(bank != null, "a bank exists")
	var g: TerrainGrid = res.height
	var top_y: float = -bank.amount
	var core_lo: float = INF
	var core_hi: float = -INF
	var max_top_slope: float = 0.0
	var max_edge_slope: float = 0.0
	var cells: int = 0
	for j: int in range(1, g.nz - 1):
		for i: int in range(1, g.nx - 1):
			var k: int = j * g.nx + i
			if res.bank_mask[k] == 0:
				continue
			var slope: float = maxf(absf(g.data[k + 1] - g.data[k - 1]), absf(g.data[k + g.nx] - g.data[k - g.nx])) / (2.0 * preset.cell_m)
			if absf(g.data[k] - top_y) < 3.0 and absf(g.data[k + 1] - top_y) < 3.0 and absf(g.data[k - 1] - top_y) < 3.0 \
					and absf(g.data[k + g.nx] - top_y) < 3.0 and absf(g.data[k - g.nx] - top_y) < 3.0:
				core_lo = minf(core_lo, g.data[k])
				core_hi = maxf(core_hi, g.data[k])
				max_top_slope = maxf(max_top_slope, slope)
				cells += 1
			else:
				max_edge_slope = maxf(max_edge_slope, slope)
	expect(cells > 50, "bank top has %d flat cells" % cells)
	expect(core_hi - core_lo < 6.0, "top range %f under 6 m" % (core_hi - core_lo))
	expect(max_edge_slope > 3.0 * max_top_slope, "edge slope %f steeper than top %f" % [max_edge_slope, max_top_slope])


func _share_above(grid: TerrainGrid, y: float) -> float:
	var c: int = 0
	for v: float in grid.data:
		if v >= y:
			c += 1
	return float(c) / float(grid.size())


func test_natural_shallows_are_off_by_default() -> void:
	var rules: TerrainRules = TerrainRules.new()
	rules.landform.bank_count = Vector2i(0, 0)
	var preset: MapPreset = MapPreset.new()
	var res: TerrainLandforms.Result = TerrainLandforms.build(preset, rules, _stations(), 31)
	expect_near(_share_above(res.height, -50.0), 0.0, 0.0001, "no ground above 50 m without the terrace")


func test_natural_shallows_make_a_terrace_and_a_ramp() -> void:
	# The seeds include 49 and 4, which lost their terrace to a strong grade before the field was left unclamped (#2311).
	var preset: MapPreset = MapPreset.new()
	for seed_value: int in [31, 49, 4]:
		var rules: TerrainRules = TerrainRules.new()
		rules.landform.bank_count = Vector2i(0, 0)
		rules.landform.shallow_terrace_share = 0.06
		rules.landform.grade_strength = Vector2(0.6, 1.0)
		var step: TerrainLandforms.Result = TerrainLandforms.build(preset, rules, _stations(), seed_value)
		rules.landform.shallow_ramp_share = 0.08
		var ramp: TerrainLandforms.Result = TerrainLandforms.build(preset, rules, _stations(), seed_value)
		var top: float = -INF
		for v: float in ramp.height.data:
			top = maxf(top, v)
		expect(top <= -rules.landform.shallow_ceiling_m + 0.01, "seed %d: nothing above the ceiling (top %.1f)" % [seed_value, top])
		expect(_share_above(step.height, -50.0) >= 0.03, "seed %d: the terrace alone is shallow ground (%.3f)" % [seed_value, _share_above(step.height, -50.0)])
		expect(_share_above(ramp.height, -50.0) >= _share_above(step.height, -50.0), "seed %d: the ramp adds shallow ground" % seed_value)
		# The ramp lifts the ground below the terrace toward it: more of the map lies above 70 m.
		expect(_share_above(ramp.height, -70.0) > _share_above(step.height, -70.0) + 0.01, "seed %d: the ramp widens the rise (%.3f against %.3f)" % [
				seed_value, _share_above(ramp.height, -70.0), _share_above(step.height, -70.0)])
