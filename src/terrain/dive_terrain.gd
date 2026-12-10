class_name DiveTerrain
extends RefCounted
## The terrain a dive is played on: the default map preset, the placeholder station list and the default rules,
## run through [TerrainGenerator] for a seed. Generation takes seconds, so the result is cached per seed for the
## life of the process (a test run builds many Games; a session builds one). The network stage runs on every peer
## (it is deterministic from the seed; nothing is synced) while [member with_network] is on; the test runner turns
## it off, since it costs about 1.5 s per distinct seed and most tests never read it.
##
## Seed policy: a seed the gates reject is followed by [constant SEED_TRIES] - 1 others derived from it
## ([method seed_candidates]), and the first viable map is played; [member TerrainOutput.seed_value] says which. The
## result is cached under the seed that was asked for, and every peer derives the same list, so nothing is synced.
## If no candidate is viable the first seed's map is still played: its grids, start, territory and placements are
## all filled in; only the gate's promise about them is broken. The reasons are logged. The constructor (#981)
## owns real selection.

## A seed the placeholder list passes both gates on (found by scanning; the constructor, #981, owns real selection).
const DEFAULT_SEED: int = 31
## How many seeds a dive tries before it plays a rejected map (the asked seed, then derived ones).
const SEED_TRIES: int = 6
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


## The rules the dive map is built with: the defaults, with natural shallows in place of the banks and the remap
## (#2311). A shallow terrace takes the top of the base field, a long ramp leads up to it and a grade across the
## map gathers both against one side, like a coast. Nothing is stretched afterwards: the remap is off, and the
## shallow gate only asks that some shallow ground exists and that it is not scattered in slivers.
static func dive_rules(_seed_value: int = -1) -> TerrainRules:
	var rules: TerrainRules = TerrainRules.new()
	if with_banks:
		return rules
	rules.landform.bank_count = Vector2i(0, 0)
	rules.landform.shallow_terrace_share = 0.06
	rules.landform.shallow_ramp_share = 0.08
	rules.landform.grade_strength = Vector2(0.3, 0.6)
	rules.shallow.target_share = 0.0
	rules.shallow.min_share = 0.03
	# Two or three separate shallow areas are fine; the largest only has to hold 30% of the shallow ground.
	rules.shallow.min_patch_share = 0.3
	return rules


## The seeds a dive tries for [param seed_value], in order: itself, then [constant SEED_TRIES] - 1 derived from it.
static func seed_candidates(seed_value: int) -> Array[int]:
	var seeds: Array[int] = [seed_value]
	for k: int in range(1, SEED_TRIES):
		seeds.append((seed_value * 1000003 + k * 7919) & 0x7fffffff)
	return seeds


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
	var out: TerrainOutput = TerrainGenerator.generate_first_viable(pre, st, rules, seed_candidates(seed_value), null, with_network)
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
	var job: TerrainJob = TerrainJob.start(pre, st, rules, seed_value, null, with_network, seed_candidates(seed_value).slice(1))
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
		push_warning("terrain seed %d rejected at the %s, and no other of %d tries was viable: %s" % [seed_value,
				out.stopped_at, SEED_TRIES, "; ".join(out.reasons)])
	elif out.seed_value != seed_value:
		print("terrain: seed %d was rejected; playing seed %d" % [seed_value, out.seed_value])
	if disk_key != "":
		TerrainCache.store(disk_key, out)
	if out.height == null or out.territory.is_empty():
		out = null
	_cache[key] = out
	return out


## Where the sub starts for a seed: the surface, above the start point.
static func sub_start(out: TerrainOutput) -> Vector3:
	return Vector3(out.start.x, 0.0, out.start.y)
