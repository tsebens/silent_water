class_name BiomeDef
extends Resource
## One biome: where it may occur, as limits over the terrain maps. A cell is eligible when every limit holds; nearer the
## edge of a limit the biome's weight ramps down so neighbouring biomes interleave ([BiomeMap]). Content, not code:
## add a file under assets/biomes/ to add a biome.

## Lookup key; what decorations name in [member DecorationDef.biomes].
@export var id: StringName = &""
@export var display_name: String = ""
## Metres below the surface (positive down).
@export var depth_min: float = 0.0
@export var depth_max: float = 10000.0
## Allowed [LandformClasses] names (e.g. &"ridge"). Empty means any.
@export var landforms: Array[StringName] = []
## Ground slope, degrees.
@export_range(0.0, 90.0, 0.1) var slope_min: float = 0.0
@export_range(0.0, 90.0, 0.1) var slope_max: float = 90.0
## Sediment thickness, metres.
@export var sediment_min: float = 0.0
@export var sediment_max: float = 10000.0
## Metres to the nearest vent; only the upper limit is used (a vent field hugs its vents).
@export var vent_distance_max: float = 1.0e9
## How much silt settles on rocks here, 0 (none) to 1 (upward faces covered, a bank against the base): the decorator
## blends it by biome weight and the rock shader draws it (#2299).
@export_range(0.0, 1.0, 0.01) var rock_silt: float = 0.0
## Higher wins where biomes overlap. Each step is worth [constant BiomeMap.PRIORITY_BASE] times the weight.
@export var priority: int = 0
@export_group("Edges")
## Width of the ramp inside each limit, in the limit's own unit.
@export var depth_ramp_m: float = 25.0
@export var slope_ramp_deg: float = 4.0
@export var sediment_ramp_m: float = 0.5
@export var vent_ramp_m: float = 25.0
