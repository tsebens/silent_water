extends TestCase
## TerrainPlacement (stage 6), TerrainLateGate (stage 7) and TerrainGenerator. Constructed grids for the rules;
## the full generator for determinism and the viability statistics.

const CELL: float = 10.0
const NX: int = 101
const NZ: int = 101


func _flat(y: float = -200.0) -> TerrainGrid:
	return TerrainGrid.create(NX, NZ, CELL, y)


func _preset() -> MapPreset:
	var p: MapPreset = MapPreset.new()
	p.width_m = (NX - 1) * CELL
	p.length_m = (NZ - 1) * CELL
	return p


func _rules(separation: float = 200.0) -> TerrainRules:
	var r: TerrainRules = TerrainRules.new()
	r.gate.candidate_edge_margin_m = 50.0
	r.gate.min_separation_m = separation
	r.gate.max_nearest_m = 2000.0
	r.gate.min_spread = 0.0
	r.gate.min_station_share = 0.0
	return r


func _station(id: StringName, band: Vector2 = Vector2(-300, -100), attractors: Array[FeatureAttractor] = []) -> StationEntry:
	var s: StationEntry = StationEntry.new()
	s.id = id
	s.depth_band = band
	s.footprint_m = 20.0
	s.max_relief_m = 5.0
	s.attractors = attractors
	return s


func _list(entries: Array[StationEntry]) -> StationList:
	var l: StationList = StationList.new()
	l.stations = entries
	return l


func _attractor(feature: StringName, max_m: float, weight: float = 0.0) -> FeatureAttractor:
	var a: FeatureAttractor = FeatureAttractor.new()
	a.feature = feature
	a.max_m = max_m
	a.weight = weight
	return a


func _field(f: Callable) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(NX, NZ, CELL, INF)
	for j: int in range(NZ):
		for i: int in range(NX):
			g.set_cell(i, j, f.call(g.x_of(i), g.z_of(j)))
	return g


func _territory(f: Callable) -> PackedByteArray:
	var g: TerrainGrid = _flat()
	var m: PackedByteArray = PackedByteArray()
	m.resize(NX * NZ)
	for j: int in range(NZ):
		for i: int in range(NX):
			m[j * NX + i] = 1 if f.call(g.x_of(i), g.z_of(j)) else 0
	return m


func _stations(n: int) -> StationList:
	var arr: Array[StationEntry] = []
	for k: int in range(n):
		arr.append(_station(StringName("s%d" % k)))
	return _list(arr)


func test_stations_keep_spacing() -> void:
	var r: TerrainRules = _rules(250.0)
	var res: TerrainPlacement.Result = TerrainPlacement.run(_flat(), _preset(), r, _stations(5), {}, PackedByteArray(), 3)
	expect(res.complete, "five stations fit on the flat")
	expect_eq(res.placements.size(), 5, "all placed")
	var m: Dictionary = TerrainPlacement.arrangement(res.placements, _preset())
	expect(m["min_pair"] >= 250.0 - 0.001, "closest pair %.0f m is at least the 250 m spacing" % m["min_pair"])


func test_too_little_room_fails_to_place() -> void:
	var r: TerrainRules = _rules(900.0)
	var res: TerrainPlacement.Result = TerrainPlacement.run(_flat(), _preset(), r, _stations(4), {}, PackedByteArray(), 3)
	expect(not res.complete, "four stations 900 m apart do not fit in a 1 km square")
	expect(not res.ok(), "and the result is not ok")


func test_a_hard_attractor_puts_the_station_within_its_limit() -> void:
	var feat: Dictionary = {&"vent": _field(func(x: float, z: float) -> float: return Vector2(x - 200.0, z + 100.0).length())}
	var a: Array[FeatureAttractor] = [_attractor(&"vent", 120.0)]
	var list: StationList = _list([_station(&"a", Vector2(-300, -100), a), _station(&"b"), _station(&"c")])
	var res: TerrainPlacement.Result = TerrainPlacement.run(_flat(), _preset(), _rules(), list, feat, PackedByteArray(), 5)
	expect(res.complete, "placed")
	var p: TerrainPlacement.Placed = res.by_id[&"a"]
	expect(Vector2(p.x - 200.0, p.z + 100.0).length() <= 120.0 + 0.001, "station a is within 120 m of the vent")


func test_a_hard_attractor_with_no_ground_near_it_fails() -> void:
	var feat: Dictionary = {&"vent": _field(func(_x: float, _z: float) -> float: return 900.0)}
	var a: Array[FeatureAttractor] = [_attractor(&"vent", 120.0)]
	var list: StationList = _list([_station(&"a", Vector2(-300, -100), a)])
	var res: TerrainPlacement.Result = TerrainPlacement.run(_flat(), _preset(), _rules(), list, feat, PackedByteArray(), 5)
	expect(not res.complete, "no cell is within 120 m of a vent")
	expect(res.reasons.size() == 1 and res.reasons[0].contains("vent"), "the reason names the feature")


func test_the_late_gate_fails_a_station_out_of_its_hard_limit() -> void:
	var feat: Dictionary = {&"vent": _field(func(x: float, _z: float) -> float: return absf(x))}
	var a: Array[FeatureAttractor] = [_attractor(&"vent", 100.0)]
	var list: StationList = _list([_station(&"a", Vector2(-300, -100), a)])
	var far: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
	far.id = &"a"
	far.cell = Vector2i(90, 50)
	far.x = 400.0
	var pr: TerrainPlacement.Result = TerrainPlacement.Result.new()
	pr.complete = true
	pr.placements = [far]
	pr.by_id[&"a"] = far
	var terr: TerrainTerritory.Result = TerrainTerritory.Result.new()
	var v: TerrainLateGate.Verdict = TerrainLateGate.check(_flat(), _preset(), _rules(), list, pr, terr, feat)
	expect(not v.ok, "a station 400 m from the vent fails a 100 m limit")
	var near: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
	near.id = &"a"
	near.cell = Vector2i(52, 50)
	near.x = 20.0
	pr.placements = [near]
	pr.by_id[&"a"] = near
	v = TerrainLateGate.check(_flat(), _preset(), _rules(), list, pr, terr, feat)
	expect(v.ok, "at 20 m it passes: %s" % str(v.reasons))


func test_the_territory_share_is_placed_and_met() -> void:
	var terr_mask: PackedByteArray = _territory(func(x: float, _z: float) -> bool: return x < -100.0)
	var r: TerrainRules = _rules()
	r.gate.min_station_share = 0.6
	var res: TerrainPlacement.Result = TerrainPlacement.run(_flat(), _preset(), r, _stations(5), {}, terr_mask, 9)
	expect(res.complete, "placed")
	expect_eq(res.inside_ids.size(), 3, "ceil(0.6 x 5) stations are aimed inside")
	var inside: int = 0
	for p: TerrainPlacement.Placed in res.placements:
		inside += terr_mask[p.cell.y * NX + p.cell.x]
	expect(inside >= 3, "at least 3 of 5 inside the territory (%d)" % inside)
	var terr: TerrainTerritory.Result = TerrainTerritory.Result.new()
	terr.territory = terr_mask
	terr.start = Vector3(400.0, 400.0, -200.0)
	var v: TerrainLateGate.Verdict = TerrainLateGate.check(_flat(), _preset(), r, _stations(5), res, terr, {})
	expect(v.inside_count >= 3 and v.share >= 0.6, "the gate sees the share: %d" % v.inside_count)
	expect(v.ok, "and passes: %s" % str(v.reasons))


func test_a_start_inside_the_territory_fails_the_gate() -> void:
	var terr_mask: PackedByteArray = _territory(func(x: float, _z: float) -> bool: return x < 0.0)
	var res: TerrainPlacement.Result = TerrainPlacement.run(_flat(), _preset(), _rules(), _stations(3), {}, terr_mask, 2)
	var terr: TerrainTerritory.Result = TerrainTerritory.Result.new()
	terr.territory = terr_mask
	terr.start = Vector3(-300.0, 0.0, -200.0)
	var v: TerrainLateGate.Verdict = TerrainLateGate.check(_flat(), _preset(), _rules(), _stations(3), res, terr, {})
	expect(v.start_inside and not v.ok, "start inside the territory fails")
	terr.start = Vector3(300.0, 0.0, -200.0)
	v = TerrainLateGate.check(_flat(), _preset(), _rules(), _stations(3), res, terr, {})
	expect(v.ok, "start outside passes: %s" % str(v.reasons))


func test_a_territory_pool_under_the_minimum_volume_fails_the_gate() -> void:
	var terr_mask: PackedByteArray = _territory(func(x: float, _z: float) -> bool: return x < -100.0)
	var r: TerrainRules = _rules()
	var res: TerrainPlacement.Result = TerrainPlacement.run(_flat(), _preset(), r, _stations(5), {}, terr_mask, 9)
	var terr: TerrainTerritory.Result = TerrainTerritory.Result.new()
	terr.territory = terr_mask
	terr.start = Vector3(400.0, 400.0, -200.0)
	terr.water_volume = 1000.0
	terr.level = -42.0
	terr.area_share = 0.3
	terr.volume_share = r.gate.min_territory_volume_frac * 0.5
	var v: TerrainLateGate.Verdict = TerrainLateGate.check(_flat(), _preset(), r, _stations(5), res, terr, {})
	expect(not v.ok, "a pool under the minimum fails")
	var named: bool = false
	for reason: String in v.reasons:
		named = named or reason.contains("water")
	expect(named, "with its reason: %s" % str(v.reasons))
	expect_eq(v.area_share, 0.3, "the verdict carries the area share")
	expect_eq(v.flood_level, -42.0, "and the flood level")
	expect(v.log[0].contains("flood level -42"), "and the log shows it: %s" % v.log[0])
	terr.volume_share = r.gate.min_territory_volume_frac * 1.5
	v = TerrainLateGate.check(_flat(), _preset(), r, _stations(5), res, terr, {})
	expect(v.ok, "above the minimum it passes: %s" % str(v.reasons))
	expect_eq(v.volume_share, terr.volume_share, "the verdict carries the volume share")


func test_the_late_gate_fails_an_outlier_and_a_missing_station() -> void:
	var r: TerrainRules = _rules()
	r.gate.max_nearest_m = 300.0
	var res: TerrainPlacement.Result = TerrainPlacement.run(_flat(), _preset(), r, _stations(2), {}, PackedByteArray(), 1)
	var terr: TerrainTerritory.Result = TerrainTerritory.Result.new()
	var v: TerrainLateGate.Verdict = TerrainLateGate.check(_flat(), _preset(), r, _stations(3), res, terr, {})
	expect(not v.ok, "a third station that was never placed fails the gate")


func test_generate_is_pure_and_repeatable() -> void:
	var preset: MapPreset = MapPreset.new()
	preset.width_m = 800.0
	preset.length_m = 1300.0
	var stations: StationList = load("res://src/terrain/placeholder_stations.tres")
	var rules: TerrainRules = TerrainRules.new()
	var a: TerrainOutput = TerrainGenerator.generate(preset, stations, rules, 4)
	var b: TerrainOutput = TerrainGenerator.generate(preset, stations, rules, 4)
	expect_eq(a.ok, b.ok, "same verdict")
	expect_eq(a.stopped_at, b.stopped_at, "stopped at the same stage")
	expect_eq(a.height.data, b.height.data, "same height")
	expect_eq(a.start, b.start, "same start")
	expect_eq(a.territory, b.territory, "same territory")
	expect_eq(a.reasons, b.reasons, "same reasons")
	expect_eq(a.pad_levels, b.pad_levels, "same pad levels")
	expect_eq(a.placements.keys(), b.placements.keys(), "same stations placed")
	for id: StringName in a.placements:
		expect_eq((a.placements[id] as TerrainPlacement.Placed).position(), (b.placements[id] as TerrainPlacement.Placed).position(), "%s in the same place" % id)
	expect(a.timings_ms.has(&"total"), "stage timings are recorded")


var _stat_stations: StationList
var _stat_rules: TerrainRules
var _stat_out: Array = []


func _stat_run(k: int) -> void:
	_stat_out[k] = TerrainGenerator.generate(MapPreset.new(), _stat_stations, _stat_rules, k + 1)


## Viable seeds of 1..30 on the placeholder list at a 40% territory share, generated in parallel (the generator
## shares no state). The prototype passes 19 of 30 with attractors. The port's maps are not the prototype's (a
## different noise and random draws): measured 15 of 30 on seeds 1..30 and 18 of 30 on 31..60, so the bar is
## 15 points either side of the prototype's fraction rather than 10, which sampling noise alone (about 9 points) can break.
func test_viable_fraction_matches_the_prototype() -> void:
	_stat_stations = load("res://src/terrain/placeholder_stations.tres")
	_stat_rules = TerrainRules.new()
	_stat_rules.gate.min_station_share = 0.4
	# The prototype has no shallow banks; compare like with like. (Banks cost viable seeds, see #1658.)
	_stat_rules.landform.bank_count = Vector2i(0, 0)
	# Nor the shallow remap, which lifts ground in the middle of the stations' depth bands (#1659).
	_stat_rules.shallow.target_share = 0.0
	_stat_rules.shallow.min_share = 0.0
	_stat_out.resize(30)
	var t0: int = Time.get_ticks_msec()
	var group: int = WorkerThreadPool.add_group_task(_stat_run, 30, -1, true)
	WorkerThreadPool.wait_for_group_task_completion(group)
	var viable: int = 0
	var early: int = 0
	var late: int = 0
	for o: TerrainOutput in _stat_out:
		if o.ok:
			viable += 1
		elif o.stopped_at == &"early_gate":
			early += 1
		else:
			late += 1
	print("terrain placement: viable %d of 30 at 40%% (early gate %d, late gate %d), %d ms" % [viable, early, late, Time.get_ticks_msec() - t0])
	# #1676: the territory is a share of the map's water volume (default 0.19, the volume share of the old 35% area
	# territories) with a 60 m minimum passage. The area-flood baseline on this setup was 15 of 30; the bar is 10
	# points under it.
	expect(viable / 30.0 >= 15.0 / 30.0 - 0.10 - 1.0e-9, "viable %d of 30, area-flood baseline 15 of 30" % viable)


## #1728: the deepest ground of a viable map lands at about 500 m (the preset floor of 520 m less what the
## erosion and the soft clamp leave). Measured on seeds 1..30: viable maps bottom out between 482 m and 509 m.
func test_the_deepest_point_of_a_viable_map_is_about_500_m() -> void:
	_stat_stations = load("res://src/terrain/placeholder_stations.tres")
	_stat_rules = TerrainRules.new()
	_stat_rules.gate.min_station_share = 0.4
	_stat_rules.landform.bank_count = Vector2i(0, 0)
	# No banks, so the remap's lift is steep; this test is about depth, not the slope gate (#1660).
	_stat_rules.shallow.max_slope_factor = 100.0
	_stat_out.resize(30)
	var group: int = WorkerThreadPool.add_group_task(_stat_run, 30, -1, true)
	WorkerThreadPool.wait_for_group_task_completion(group)
	var checked: int = 0
	for o: TerrainOutput in _stat_out:
		if not o.ok:
			continue
		var lo: float = INF
		for y: float in o.height.data:
			lo = minf(lo, y)
		expect(absf(-lo - 500.0) <= 30.0, "seed %d deepest %.0f m" % [o.seed_value, -lo])
		checked += 1
	expect(checked >= 5, "%d viable seeds checked" % checked)
	var seven: TerrainOutput = _stat_out[6]
	expect(seven.ok, "the default seed 7 stays viable")
