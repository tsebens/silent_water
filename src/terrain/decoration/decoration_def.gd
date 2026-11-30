class_name DecorationDef
extends Resource
## One entry in the terrain decoration registry: what it is, where it may sit and how densely it goes down.
## Content is a Resource, so adding an entry is adding a file under assets/decorations/ (see [DecorationRegistry]).

enum Kind { ABIOTIC_PROP, BIOTIC_PROP, SPAWNER }

@export var id: StringName = &""
@export var kind: Kind = Kind.ABIOTIC_PROP
## The scene drawn (props) or instanced as the spawner (spawners).
@export var scene: PackedScene = null
## Further scenes the entry may draw instead of [member scene] (props). Each instance picks one of [member scene] and these
## from its placement hash, so a class shows several shapes. Empty keeps the single scene.
@export var variants: Array[PackedScene] = []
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
## Size distribution within [member scale_range]: the uniform draw is raised to this power, so values above 1 make most
## instances small and few large (median at 0.5^power of the range). 0 (or 1) keeps the uniform draw.
@export_range(0.0, 8.0) var scale_power: float = 0.0
## Random tilt away from the surface normal, degrees (props).
@export var tilt_max_deg: float = 0.0
@export var random_yaw: bool = true
@export var collides: bool = false
## Metres from the focus (the sub) within which a tile gets this entry. 0 keeps the site's decoration radius; a larger value
## draws big things (a rock the size of the sub) out toward the fog while small entries stay near.
@export var draw_radius: float = 0.0
## Props: how far the instance sinks into the ground along its up axis, metres at scale 1 (grows with the instance's scale).
@export var burial_depth: float = 0.0
## Props: true stands the instance on the surface normal (then tilts it); false keeps it upright on world up.
@export var align_to_normal: bool = true


## How many scenes an instance can pick from: [member scene] plus [member variants].
func scene_count() -> int:
	return (1 if scene != null else 0) + variants.size()


## The [param i]th scene of the pick list ([member scene] first, then [member variants]); null if out of range.
func scene_at(i: int) -> PackedScene:
	if scene == null:
		return variants[i] if i >= 0 and i < variants.size() else null
	if i == 0:
		return scene
	return variants[i - 1] if i >= 1 and i <= variants.size() else null


## The scale for a uniform draw [param u] in [0, 1], through [member scale_power].
func scale_for(u: float) -> float:
	var t: float = u if scale_power <= 0.0 else pow(u, scale_power)
	return lerpf(scale_range.x, scale_range.y, t)


## The distance within which the entry is drawn, given the site's default [param site_radius].
func radius_or(site_radius: float) -> float:
	return draw_radius if draw_radius > 0.0 else site_radius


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
