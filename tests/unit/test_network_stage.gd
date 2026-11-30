extends TestCase
## Network stage in the generator: determinism, sub-seed independence, full pipeline on several seeds.

static var _cache: Dictionary = {}
static var _rerun_cache: Dictionary = {}
static var _viable_seeds: Array[int] = []


func _gen(seed_value: int, tuning: NetworkTuning = null) -> TerrainOutput:
	if tuning == null and _cache.has(seed_value):
		return _cache[seed_value]
	var o: TerrainOutput = _gen_uncached(seed_value, tuning)
	if tuning == null:
		_cache[seed_value] = o
	return o


## A small map with three loose stations: the full-size site costs ~17 s a generation, this ~2 s.
## The network stage runs the same code on either; only the gates are relaxed so the small map is viable.
func _gen_uncached(seed_value: int, tuning: NetworkTuning) -> TerrainOutput:
	var preset: MapPreset = MapPreset.new()
	preset.width_m = 600.0
	preset.length_m = 1000.0
	var stations: StationList = StationList.new()
	for i: int in 3:
		var e: StationEntry = StationEntry.new()
		e.id = StringName("s%d" % i)
		e.depth_band = Vector2(-500.0, -80.0)
		e.footprint_m = 30.0
		e.max_relief_m = 30.0
		stations.stations.append(e)
	var rules: TerrainRules = TerrainRules.new()
	rules.gate.min_station_share = 0.0
	rules.gate.min_spread = 0.2
	rules.gate.candidate_edge_margin_m = 80.0
	rules.gate.min_separation_m = 150.0
	return TerrainGenerator.generate(preset, stations, rules, seed_value, tuning)


## A second untuned run of [param seed_value], kept so the determinism checks share it.
func _rerun(seed_value: int) -> TerrainOutput:
	if not _rerun_cache.has(seed_value):
		_rerun_cache[seed_value] = _gen_uncached(seed_value, null)
	return _rerun_cache[seed_value]


## The first [param n] seeds from 1 that the generator accepts (the terrain gates reject some). Found once.
func _viable(n: int) -> Array[int]:
	var sd: int = 1 if _viable_seeds.is_empty() else _viable_seeds[-1] + 1
	while _viable_seeds.size() < n and sd < 12:
		if _gen(sd).ok:
			_viable_seeds.append(sd)
		sd += 1
	return _viable_seeds.slice(0, n)


func _placement_text(o: TerrainOutput) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for id: StringName in o.placements:
		var p: TerrainPlacement.Placed = o.placements[id]
		parts.append("%s %s %s %s" % [id, p.x, p.y, p.z])
	parts.sort()
	return "\n".join(parts)


func test_two_runs_same_digest() -> void:
	var sd: int = _viable(1)[0]
	var a: TerrainOutput = _gen(sd)
	var b: TerrainOutput = _rerun(sd)
	expect(a.ok, "seed %d not viable: %s" % [sd, ", ".join(a.reasons)])
	expect(a.network != null and not a.network.junctions.is_empty(), "no network record")
	expect_eq(a.network.digest(), b.network.digest(), "digests differ")


func test_network_tuning_leaves_terrain_alone() -> void:
	var sd: int = _viable(1)[0]
	var base: TerrainOutput = _gen(sd)
	var t: NetworkTuning = NetworkTuning.new()
	t.dead_line_fraction = 0.5
	t.hub_line_count = Vector2i(2, 3)
	t.slope_cost = 20.0
	var other: TerrainOutput = _gen(sd, t)
	expect(base.ok and other.ok, "not viable")
	expect(base.height.data == other.height.data, "terrain height changed")
	expect_eq(_placement_text(base), _placement_text(other), "placement changed")
	expect(base.network.digest() != other.network.digest(), "tuning had no effect on the record")


func test_full_pipeline_several_seeds() -> void:
	var seeds: Array[int] = _viable(2)
	expect_eq(seeds.size(), 2, "fewer than two viable seeds in 1..11")
	for sd: int in seeds:
		var o: TerrainOutput = _gen(sd)
		expect(o.network != null and not o.network.lines.is_empty(), "seed %d: no network" % sd)
		for l: NetworkLine in o.network.lines:
			expect(l.polyline.size() >= 2, "seed %d line %d unrouted" % [sd, l.id])
		expect_eq(o.network.digest(), _rerun(sd).network.digest(), "seed %d digest differs" % sd)


func _climb_per_km(o: TerrainOutput) -> float:
	var climb: float = 0.0
	var len: float = 0.0
	for l: NetworkLine in o.network.lines:
		len += RouteSmoothing.length(l.polyline)
		for k: int in range(1, l.polyline.size()):
			climb += absf(l.polyline[k].y - l.polyline[k - 1].y)
	return climb / maxf(len / 1000.0, 0.001)


func test_height_change_cost_lowers_climb() -> void:
	var sd: int = _viable(1)[0]
	var old: NetworkTuning = NetworkTuning.new()
	old.height_change_cost = 0.0
	var before: float = _climb_per_km(_gen(sd, old))
	var after: float = _climb_per_km(_gen(sd))
	print("climb+descent per km, seed %d: before %.1f m, after %.1f m" % [sd, before, after])
	expect(after < before, "climb per km %f not below %f" % [after, before])
