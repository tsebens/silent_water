extends TestCase
## TerrainGenerator: the share of viable seeds on the dive's own rules and stations (30 full maps). Split out of test_terrain_placement.gd so the unit shards can run it in parallel with the rest (#2293).

var _stat_stations: StationList
var _stat_rules: TerrainRules
var _stat_out: Array = []


func _stat_run(k: int) -> void:
	_stat_out[k] = TerrainGenerator.generate(DiveTerrain.preset(), _stat_stations, _stat_rules, k + 1)


## Viable seeds of 1..30 with what the game plays: DiveTerrain's preset, stations and rules, at the full territory
## share (#2311). Generated in parallel (the generator shares no state). Measured 9 of 30 on seeds 1..30 and 17 of
## 30 on 31..60; sampling noise alone is about 9 points, so the bar is 10 points under the lower figure. With
## DiveTerrain.SEED_TRIES tries per dive, 6 of 30 still gives a playable map about three times in four.
func test_viable_fraction_on_the_dive_rules() -> void:
	_stat_stations = DiveTerrain.stations()
	_stat_rules = DiveTerrain.dive_rules()
	_stat_out.resize(30)
	var t0: int = Time.get_ticks_msec()
	var group: int = WorkerThreadPool.add_group_task(_stat_run, 30, -1, true)
	WorkerThreadPool.wait_for_group_task_completion(group)
	var viable: int = 0
	var stopped: Dictionary = {}
	for o: TerrainOutput in _stat_out:
		if o.ok:
			viable += 1
		else:
			stopped[o.stopped_at] = int(stopped.get(o.stopped_at, 0)) + 1
	print("terrain viability: viable %d of 30 on the dive rules (rejected at %s), %d ms" % [viable, str(stopped), Time.get_ticks_msec() - t0])
	expect(viable >= 6, "viable %d of 30, measured 9 of 30" % viable)
