class_name DiveTerrain
extends RefCounted
## The terrain a dive is played on: the default map preset, the placeholder station list and the default rules,
## run through [TerrainGenerator] for a seed. Generation takes seconds, so the result is cached per seed for the
## life of the process (a test run builds many Games; a session builds one). The network stage runs on every peer
## (it is deterministic from the seed; nothing is synced) while [member with_network] is on; the test runner turns
## it off, since it costs about 1.5 s per distinct seed and most tests never read it.
##
## Seed policy (retrying a rejected seed) belongs to the constructor, #981. Until then a seed whose late gate
## rejects it is still played: its grids, start, territory and placements are all filled in; only the gate's
## promise about them is broken. The reasons are logged.

## A seed the placeholder list passes both gates on (found by scanning; the constructor, #981, owns real selection).
const DEFAULT_SEED: int = 31
## Seeds whose dive keeps one shallow bank (measured viable); the others have none.
const BANK_SEEDS: Array[int] = [31]
const STATIONS_PATH: String = "res://src/terrain/placeholder_stations.tres"
## The placeholder station the scan objective anchors to.
const OBJECTIVE_STATION: StringName = &"station_b"

## Whether [method output] runs the network stage. On for a played game; tests that build many games switch it off.
static var with_network: bool = true
## Whether [method dive_rules] keeps the shallow banks (the default rules). Off for a played dive; the world-shot
## tool turns it on (`--banks`) to photograph a bank. Set it before the first [method output] call.
static var with_banks: bool = false
## Whether finished runs are stored in, and looked up from, [TerrainCache] on disk. The test runner turns it off.
static var cache_enabled: bool = true
static var _cache: Dictionary = {}  # key: see _key
static var _jobs: Dictionary = {}  # running jobs, same key
## How many times [method output] ran the generator itself, on the calling thread (a cache miss). The async start
## path keeps this from rising on the main thread (#1808).
static var sync_generations: int = 0


static func preset() -> MapPreset:
	return MapPreset.new()


## The rules the dive map is built with: the defaults, without shallow banks. The dive's routes and objectives are
## tuned to ground no higher than 60 m below the surface; banks rise to 5 m and would block them. A seed in
## [constant BANK_SEEDS] keeps exactly one bank, so its sunlit band is a real reef and not a sliver (#2047).
static func dive_rules(seed_value: int = -1) -> TerrainRules:
	var rules: TerrainRules = TerrainRules.new()
	if with_banks:
		return rules
	rules.landform.bank_count = Vector2i(1, 1) if BANK_SEEDS.has(seed_value) else Vector2i(0, 0)
	# With no banks the remap lifts the whole shallow share from nothing, which steepens it past the bank bound.
	rules.shallow.max_slope_factor = 3.0
	return rules


static func stations() -> StationList:
	return load(STATIONS_PATH) as StationList


## The generator output for [param seed_value]; cached. Null if the run stopped before the territory stage.
## Blocks while it generates; [method begin_output] does the same on a worker.
static func output(seed_value: int = DEFAULT_SEED) -> TerrainOutput:
	var key: int = _key(seed_value)
	if _cache.has(key):
		return _cache[key] as TerrainOutput
	var pre: MapPreset = preset()
	var st: StationList = stations()
	var rules: TerrainRules = dive_rules(seed_value)
	var disk_key: String = _disk_key(pre, st, rules, seed_value)
	var cached: TerrainOutput = TerrainCache.load_entry(disk_key) if disk_key != "" else null
	if cached != null:
		return _finish(key, seed_value, cached, "")
	sync_generations += 1
	var out: TerrainOutput = TerrainGenerator.generate(pre, st, rules, seed_value, null, with_network)
	return _finish(key, seed_value, out, disk_key)


## The same output on a worker: an already-done job on a cache hit, the running job if one is under way for this
## seed, otherwise a new one. Poll it; the output is cached when it finishes.
static func begin_output(seed_value: int = DEFAULT_SEED) -> TerrainJob:
	var key: int = _key(seed_value)
	if _cache.has(key):
		return TerrainJob.completed(_cache[key] as TerrainOutput)
	var running: TerrainJob = _jobs.get(key) as TerrainJob
	if running != null:
		return running
	var pre: MapPreset = preset()
	var st: StationList = stations()
	var rules: TerrainRules = dive_rules(seed_value)
	var disk_key: String = _disk_key(pre, st, rules, seed_value)
	var cached: TerrainOutput = TerrainCache.load_entry(disk_key) if disk_key != "" else null
	if cached != null:
		return TerrainJob.completed(_finish(key, seed_value, cached, ""))
	var job: TerrainJob = TerrainJob.start(pre, st, rules, seed_value, null, with_network)
	job.on_done = func(out: TerrainOutput) -> void:
		_jobs.erase(key)
		_finish(key, seed_value, out, disk_key, true)
	_jobs[key] = job
	return job


## The disk cache key for these inputs, or "" when the disk cache is off.
static func _disk_key(pre: MapPreset, st: StationList, rules: TerrainRules, seed_value: int) -> String:
	if not cache_enabled:
		return ""
	return TerrainCache.key(pre, st, rules, seed_value, null, with_network)


static func _key(seed_value: int) -> int:
	return (seed_value * 2 + (1 if with_network else 0)) * 2 + (1 if with_banks else 0)


## Log, trim and cache a finished run (on disk too when [param disk_key] is set). Null if it stopped before the
## territory stage.
static func _finish(key: int, seed_value: int, out: TerrainOutput, disk_key: String,
		waited: bool = false) -> TerrainOutput:
	StartupTimings.mark("terrain_generate", waited)
	for stage: Variant in out.timings_ms:
		StartupTimings.detail("terrain " + str(stage), float(out.timings_ms[stage]))
	if not out.ok:
		push_warning("terrain seed %d rejected at the %s: %s" % [seed_value, out.stopped_at, "; ".join(out.reasons)])
	if disk_key != "":
		TerrainCache.store(disk_key, out)
	if out.height == null or out.territory.is_empty():
		out = null
	_cache[key] = out
	return out


## Where the sub starts for a seed: the surface, above the start point.
static func sub_start(out: TerrainOutput) -> Vector3:
	return Vector3(out.start.x, 0.0, out.start.y)
