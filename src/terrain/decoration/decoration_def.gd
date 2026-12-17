@tool
class_name DecorationDef
extends Resource
## One entry in the terrain decoration registry: what it is, where it may sit and how densely it goes down.
## Content is a Resource, so adding an entry is adding a file under assets/decorations/ (see [DecorationRegistry]).

enum Kind { ABIOTIC_PROP, BIOTIC_PROP, SPAWNER }
## Where in the water the entry lives: on the seabed, within [constant DEMERSAL_LIFT_M] of it, or at depth over open water.
enum Habitat { BENTHIC, DEMERSAL, PELAGIC }

## How far above the floor a demersal entry may sit, metres.
const DEMERSAL_LIFT_M: float = 5.0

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
## Biota only. Benthic and demersal entries read the seabed depth; pelagic ones are placed at a depth inside their band
## over any seabed deeper than the band's top. The default keeps today's behaviour (benthic, metre range).
@export var habitat: Habitat = Habitat.BENTHIC
## Biota only. Names from [DepthBands]; empty means no band, so only [member depth_min] and [member depth_max] apply.
@export var bands: Array[StringName] = []
## Depth range below the surface, metres (positive). Used by biota only; abiotic entries ignore it. With [member bands]
## set, this narrows the depth inside the bands.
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


## The depth ranges (x = top, y = bottom, metres) the entry may occupy, already narrowed by [member depth_min] and
## [member depth_max]. Empty ranges are dropped. [param deepest_m] is the deepest ground, for the last band.
func depth_ranges(depth_bands: DepthBands, deepest_m: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if bands.is_empty() or depth_bands == null:
		out.append(Vector2(depth_min, depth_max))
		return out
	for b: StringName in bands:
		var r: Vector2 = depth_bands.range_of(b, deepest_m)
		if r.x < 0.0:
			continue
		var lo: float = maxf(r.x, depth_min)
		var hi: float = minf(r.y, depth_max)
		if hi >= lo:
			out.append(Vector2(lo, hi))
	return out


## True if the entry fits the place. [param depth] is the seabed depth in metres below the surface and only matters for
## biota. Without [param depth_bands] (or without [member bands]) the metre range alone decides, as before.
func fits(biome: StringName, landform: StringName, slope_deg: float, depth: float,
		depth_bands: DepthBands = null, deepest_m: float = 0.0) -> bool:
	if not biomes.has(biome):
		return false
	if not landforms.is_empty() and not landforms.has(landform):
		return false
	if slope_deg < slope_min or slope_deg > slope_max:
		return false
	if is_biotic() and not _fits_depth(depth, depth_bands, deepest_m):
		return false
	return true


func _fits_depth(depth: float, depth_bands: DepthBands, deepest_m: float) -> bool:
	if habitat != Habitat.PELAGIC:
		for r: Vector2 in depth_ranges(depth_bands, deepest_m):
			if depth >= r.x and depth <= r.y:
				return true
		return false
	# Pelagic: the floor must lie deeper than the top of some range, so there is water to hold the creature.
	for r: Vector2 in depth_ranges(depth_bands, deepest_m):
		if depth > r.x:
			return true
	return false


## The depth a pelagic entry is placed at over a floor [param floor_depth] deep, for a uniform draw [param u] in [0, 1]:
## inside the first range the floor reaches, never below the floor.
func pelagic_depth(floor_depth: float, u: float, depth_bands: DepthBands, deepest_m: float) -> float:
	var usable: Array[Vector2] = []
	for r: Vector2 in depth_ranges(depth_bands, deepest_m):
		if floor_depth > r.x:
			usable.append(Vector2(r.x, minf(r.y, floor_depth)))
	if usable.is_empty():
		return floor_depth
	var total: float = 0.0
	for r: Vector2 in usable:
		total += r.y - r.x
	var t: float = u * total
	for r: Vector2 in usable:
		if t <= r.y - r.x:
			return r.x + t
		t -= r.y - r.x
	return usable[-1].y
