extends TestCase
## TerrainJob: a worker run equals the synchronous run, reports each stage in order, finishes rejected runs,
## and DiveTerrain.begin_output returns a done job on a cache hit.

var _stages: Array[StringName] = []


## A small map with three loose stations (as test_terrain_output_codec); [param relax] makes most seeds viable,
## otherwise the early gate rejects the run.
func _inputs(relax: bool) -> Array:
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
	if relax:
		rules.gate.min_station_share = 0.0
		rules.gate.min_spread = 0.2
		rules.gate.candidate_edge_margin_m = 80.0
		rules.gate.min_separation_m = 150.0
	else:
		rules.gate.candidate_edge_margin_m = 5000.0
	return [preset, stations, rules]


func _sync(inp: Array, seed_value: int, with_network: bool, cb: Callable = Callable()) -> TerrainOutput:
	return TerrainGenerator.generate(inp[0], inp[1], inp[2], seed_value, null, with_network, cb)


func _job(inp: Array, seed_value: int, with_network: bool) -> TerrainJob:
	return TerrainJob.start(inp[0], inp[1], inp[2], seed_value, null, with_network)


## Encoded bytes with the wall-clock fields blanked.
func _bytes(out: TerrainOutput) -> PackedByteArray:
	out.timings_ms = {}
	out.log = PackedStringArray()
	if out.biome_map != null:
		out.biome_map.elapsed_ms = 0
		out.biome_map.log = PackedStringArray()
	for v: Variant in [out.early_verdict, out.late_verdict]:
		if v != null:
			if "elapsed_ms" in v:
				v.elapsed_ms = 0
			v.log = PackedStringArray()
	return TerrainOutputCodec.encode(out)


func _record(stage: StringName) -> void:
	_stages.append(stage)


func test_job_matches_synchronous_generate() -> void:
	var inp: Array = _inputs(true)
	var seed_value: int = -1
	var want: TerrainOutput = null
	for sd: int in range(1, 12):
		want = _sync(inp, sd, true)
		if want.ok:
			seed_value = sd
			break
	expect(seed_value >= 0, "a viable seed exists")
	if seed_value < 0:
		return
	var job: TerrainJob = _job(inp, seed_value, true)
	var got: TerrainOutput = job.wait()
	expect(job.is_done())
	expect_eq(job.progress(), 1.0)
	expect_eq(job.stage, &"done")
	expect(got.ok)
	expect(got.network != null, "network ran")
	expect_eq(_bytes(got), _bytes(want))


func test_callback_fires_once_per_stage_in_order() -> void:
	var inp: Array = _inputs(true)
	for sd: int in range(1, 12):
		_stages.clear()
		var out: TerrainOutput = _sync(inp, sd, true, _record)
		if not out.ok:
			continue
		var want: Array[StringName] = TerrainJob.STAGES.duplicate()
		want.append(&"done")
		expect_eq(_stages, want)
		return
	expect(false, "no viable seed")


func test_without_network_skips_that_stage() -> void:
	var inp: Array = _inputs(true)
	for sd: int in range(1, 12):
		_stages.clear()
		var out: TerrainOutput = _sync(inp, sd, false, _record)
		if not out.ok:
			continue
		expect(not _stages.has(&"network"))
		expect_eq(_stages.back(), &"done")
		var job: TerrainJob = _job(inp, sd, false)
		job.wait()
		expect_eq(job.progress(), 1.0)
		return
	expect(false, "no viable seed")


func test_rejected_run_still_finishes() -> void:
	var inp: Array = _inputs(false)
	_stages.clear()
	var sync_out: TerrainOutput = _sync(inp, 1, true, _record)
	expect(not sync_out.ok)
	expect_eq(_stages.back(), &"done")
	expect_eq(_stages.count(&"done"), 1)
	var job: TerrainJob = _job(inp, 1, true)
	var got: TerrainOutput = job.wait()
	expect(job.is_done())
	expect(not got.ok)
	expect_eq(got.stopped_at, &"early_gate")
	expect_eq(job.progress(), 1.0)


func test_progress_is_monotonic_and_below_one_until_done() -> void:
	var inp: Array = _inputs(true)
	var job: TerrainJob = _job(inp, 3, true)
	var last: float = 0.0
	while not job.poll():
		var p: float = job.progress()
		expect(p >= last and p < 1.0, "progress %f after %f" % [p, last])
		last = p
		OS.delay_msec(1)
	expect_eq(job.progress(), 1.0)


func test_on_done_runs_once_on_poll() -> void:
	var inp: Array = _inputs(false)
	var job: TerrainJob = _job(inp, 1, true)
	var calls: Array[int] = [0]
	job.on_done = func(_o: TerrainOutput) -> void: calls[0] += 1
	job.wait()
	job.poll()
	expect_eq(calls[0], 1)


func test_begin_output_returns_done_job_on_cache_hit() -> void:
	var was: bool = DiveTerrain.with_network
	DiveTerrain.with_network = false
	var seed_value: int = DiveTerrain.DEFAULT_SEED
	var first: TerrainJob = DiveTerrain.begin_output(seed_value)
	var out: TerrainOutput = first.wait()
	var again: TerrainJob = DiveTerrain.begin_output(seed_value)
	expect(again.is_done(), "cache hit is done at once")
	expect_eq(again.progress(), 1.0)
	expect(again.output() == out, "same cached output")
	expect(DiveTerrain.output(seed_value) == out, "synchronous output shares the cache")
	DiveTerrain.with_network = was
