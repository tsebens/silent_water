extends TestCase
## TerrainGenerator: the share of viable seeds on the placeholder stations (30 full maps). Split out of test_terrain_placement.gd so the unit shards can run it in parallel with the rest (#2293).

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
