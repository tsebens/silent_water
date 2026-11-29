class_name DiveTerrain
extends RefCounted
## The terrain a dive is played on: the default map preset, the placeholder station list and the default rules,
## run through [TerrainGenerator] for a seed. Generation takes seconds, so the result is cached per seed for the
## life of the process (a test run builds many Games; a session builds one). The network stage is skipped: the
## game does not read it yet, and it costs every instance of a session about 1.5 s of start-up.
##
## Seed policy (retrying a rejected seed) belongs to the constructor, #981. Until then a seed whose late gate
## rejects it is still played: its grids, start, territory and placements are all filled in; only the gate's
## promise about them is broken. The reasons are logged.

## A seed the placeholder list passes both gates on (found by scanning; the constructor, #981, owns real selection).
const DEFAULT_SEED: int = 31
const STATIONS_PATH: String = "res://src/terrain/placeholder_stations.tres"
## The placeholder station the scan objective anchors to.
const OBJECTIVE_STATION: StringName = &"station_b"

static var _cache: Dictionary = {}


static func preset() -> MapPreset:
	return MapPreset.new()


static func stations() -> StationList:
	return load(STATIONS_PATH) as StationList


## The generator output for [param seed_value]; cached. Null if the run stopped before the territory stage.
static func output(seed_value: int = DEFAULT_SEED) -> TerrainOutput:
	if _cache.has(seed_value):
		return _cache[seed_value] as TerrainOutput
	var out: TerrainOutput = TerrainGenerator.generate(preset(), stations(), TerrainRules.new(), seed_value, null, false)
	if not out.ok:
		push_warning("terrain seed %d rejected at the %s: %s" % [seed_value, out.stopped_at, "; ".join(out.reasons)])
	if out.height == null or out.territory.is_empty():
		out = null
	_cache[seed_value] = out
	return out


## Where the sub starts for a seed: the surface, above the start point.
static func sub_start(out: TerrainOutput) -> Vector3:
	return Vector3(out.start.x, 0.0, out.start.y)
