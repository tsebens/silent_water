extends TestCase
## TerrainGenerator: how deep a viable map goes (30 full maps). Split out of test_terrain_placement.gd so the unit shards can run it in parallel with the rest (#2293).

var _stat_stations: StationList
var _stat_rules: TerrainRules
var _stat_out: Array = []


func _stat_run(k: int) -> void:
	_stat_out[k] = TerrainGenerator.generate(MapPreset.new(), _stat_stations, _stat_rules, k + 1)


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
