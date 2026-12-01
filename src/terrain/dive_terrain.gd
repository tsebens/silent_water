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
const STATIONS_PATH: String = "res://src/terrain/placeholder_stations.tres"
## The placeholder station the scan objective anchors to.
const OBJECTIVE_STATION: StringName = &"station_b"

## Whether [method output] runs the network stage. On for a played game; tests that build many games switch it off.
static var with_network: bool = true
## Whether [method dive_rules] keeps the shallow banks (the default rules). Off for a played dive; the world-shot
## tool turns it on (`--banks`) to photograph a bank. Set it before the first [method output] call.
static var with_banks: bool = false
static var _cache: Dictionary = {}  # key: (seed * 2 + with_network) * 2 + with_banks


static func preset() -> MapPreset:
	return MapPreset.new()


## The rules the dive map is built with: the defaults, without shallow banks. The dive's routes and objectives are
## tuned to ground no higher than 60 m below the surface; banks rise to 5 m and would block them.
static func dive_rules() -> TerrainRules:
	var rules: TerrainRules = TerrainRules.new()
	if with_banks:
		return rules
	rules.landform.bank_count = Vector2i(0, 0)
	# With no banks the remap lifts the whole shallow share from nothing, which steepens it past the bank bound.
	rules.shallow.max_slope_factor = 3.0
	return rules


static func stations() -> StationList:
	return load(STATIONS_PATH) as StationList


## The generator output for [param seed_value]; cached. Null if the run stopped before the territory stage.
static func output(seed_value: int = DEFAULT_SEED) -> TerrainOutput:
	var key: int = (seed_value * 2 + (1 if with_network else 0)) * 2 + (1 if with_banks else 0)
	if _cache.has(key):
		return _cache[key] as TerrainOutput
	var out: TerrainOutput = TerrainGenerator.generate(preset(), stations(), dive_rules(), seed_value, null, with_network)
	StartupTimings.mark("terrain_generate")
	for stage: Variant in out.timings_ms:
		StartupTimings.detail("terrain " + str(stage), float(out.timings_ms[stage]))
	if not out.ok:
		push_warning("terrain seed %d rejected at the %s: %s" % [seed_value, out.stopped_at, "; ".join(out.reasons)])
	if out.height == null or out.territory.is_empty():
		out = null
	_cache[key] = out
	return out


## Where the sub starts for a seed: the surface, above the start point.
static func sub_start(out: TerrainOutput) -> Vector3:
	return Vector3(out.start.x, 0.0, out.start.y)
