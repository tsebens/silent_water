class_name DecorationDef
extends Resource
## One entry in the terrain decoration registry: what it is, where it may sit and how densely it goes down.
## Content is a Resource, so adding an entry is adding a file under assets/decorations/ (see [DecorationRegistry]).

enum Kind { ABIOTIC_PROP, BIOTIC_PROP, SPAWNER }

@export var id: StringName = &""
@export var kind: Kind = Kind.ABIOTIC_PROP
## The scene drawn (props) or instanced as the spawner (spawners).
@export var scene: PackedScene = null
## Biomes (ids) the entry may appear in. Empty means none.
@export var biomes: Array[StringName] = []
## Landform classes it may sit on. Empty means any.
@export var landforms: Array[StringName] = []
## Slope limits in degrees.
@export var slope_min: float = 0.0
@export var slope_max: float = 90.0
## Depth range below the surface, metres (positive). Used by biota only; abiotic entries ignore it.
@export var depth_min: float = 0.0
@export var depth_max: float = 10000.0
## Instances (or spawners) per 100 m^2 at full biome weight.
@export var density: float = 1.0
## 0 spreads evenly; 1 gathers into tight groups.
@export_range(0.0, 1.0) var clustering: float = 0.0
@export var scale_range: Vector2 = Vector2.ONE
## Random tilt away from the surface normal, degrees (props).
@export var tilt_max_deg: float = 0.0
@export var random_yaw: bool = true
@export var collides: bool = false
## Props: how far the instance sinks into the ground along its up axis, metres at scale 1 (grows with the instance's scale).
@export var burial_depth: float = 0.0
## Props: true stands the instance on the surface normal (then tilts it); false keeps it upright on world up.
@export var align_to_normal: bool = true


func is_biotic() -> bool:
	return kind != Kind.ABIOTIC_PROP


## True if the entry fits the place. [param depth] is metres below the surface and only matters for biota.
func fits(biome: StringName, landform: StringName, slope_deg: float, depth: float) -> bool:
	if not biomes.has(biome):
		return false
	if not landforms.is_empty() and not landforms.has(landform):
		return false
	if slope_deg < slope_min or slope_deg > slope_max:
		return false
	if is_biotic() and (depth < depth_min or depth > depth_max):
		return false
	return true
