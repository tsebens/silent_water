class_name TerrainOutput
extends RefCounted
## What [TerrainGenerator] returns: the macro grids, the start point and territory, every station's placement and
## pad level, the two gate verdicts, the log and the time each stage took. Plain data; nothing here needs a scene.

## False when a gate failed; [member reasons] says why. The grids up to the failing stage are still filled in.
var ok: bool = false
## Which stage ended the run: &"early_gate", &"shallow", &"late_gate" or &"done".
var stopped_at: StringName = &"done"
var seed_value: int = 0
var reasons: PackedStringArray = PackedStringArray()

## 10 m grids.
var height: TerrainGrid = null
var sediment: TerrainGrid = null
var accumulation: TerrainGrid = null
## Feature name to a [TerrainGrid] of metres to the nearest of it.
var features: Dictionary = {}
var vents: Array[Vector3] = []
## One byte per cell, a [LandformClasses] class id, row-major as the grids. Empty until the stage has run.
var landform_classes: PackedByteArray = PackedByteArray()
## Blended biome weights per cell ([BiomeMap]); null until the stage has run.
var biome_map: BiomeMap.Result = null

## World (x, z, y) of the start point and the apex seed.
var start: Vector3 = Vector3.ZERO
var apex_seed: Vector3 = Vector3.ZERO
## One byte per cell, 1 inside the apex territory.
var territory: PackedByteArray = PackedByteArray()
var territory_cells: int = 0

## Station id to a [TerrainPlacement.Placed].
var placements: Dictionary = {}
## Station id to the level its pad is cut to (world y).
var pad_levels: Dictionary = {}

## The seabed network layout; null when the run stopped at a gate. Not synced.
var network: NetworkRecord = null
## The cliff faces that carry a rock formation, in order ([RockFormations], M36). Empty before the late gate passes.
var formations: Array[RockFormations.Formation] = []

var early_verdict: TerrainEarlyGate.Verdict = null
var late_verdict: TerrainLateGate.Verdict = null
var log: PackedStringArray = PackedStringArray()
## Stage name to milliseconds. Timing differs between runs; nothing else here does.
var timings_ms: Dictionary = {}
