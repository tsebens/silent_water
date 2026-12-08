class_name Decorator
extends RefCounted
## Placement step of terrain decoration: for one tile, a [TerrainOutput] and a [DecorationRegistry] in, a list of
## [Decorator.Placed] out. No scene nodes. For each entry whose biomes are present in the output, candidate points
## come from [PlacementSampler]; a point is kept with a probability equal to the summed weight of the entry's biomes
## that fit the place there (biome, landform, slope, and for biota the depth). Everything is a function of the map
## seed and world position, so neighbouring tiles agree and every peer gets the same result.


class Placed:
	extends RefCounted
	var def: DecorationDef = null
	## Position and orientation (up along the surface normal, tilted and yawed) with the scale in the basis.
	var transform: Transform3D = Transform3D.IDENTITY
	## Index into [method DecorationDef.scene_at]; picked from the placement hash.
	var variant: int = 0
	## Metres the instance sits above the ground the site snaps it to (demersal).
	var lift: float = 0.0
	## True when the transform's y is a water depth to keep, not ground to snap to (pelagic).
	var keep_y: bool = false
	## Silt on the instance, 0..1, from the biomes at its place ([member BiomeDef.rock_silt]); abiotic props only.
	var silt: float = 0.0


const BANDS_PATH: String = "res://assets/biota/depth_bands.tres"

static var _rock_silt: Dictionary = {}


## [member BiomeDef.rock_silt] by biome id, loaded once.
static func rock_silt_of(id: StringName) -> float:
	if _rock_silt.is_empty():
		for b: BiomeDef in BiomeMap.load_defs():
			_rock_silt[b.id] = b.rock_silt
	return float(_rock_silt.get(id, 0.0))


## The silt at cell ([param i], [param j]): each biome's [member BiomeDef.rock_silt] weighted by its share of the cell.
static func silt_at(bm: BiomeMap.Result, i: int, j: int) -> float:
	var total: float = 0.0
	var silt: float = 0.0
	for s: int in range(bm.ids.size()):
		var w: float = bm.weight_at(i, j, s)
		total += w
		silt += w * rock_silt_of(bm.ids[s])
	return silt / total if total > 0.0 else 0.0


## Everything to place inside [param rect] (world x, z; half-open).
static func place(out: TerrainOutput, registry: DecorationRegistry, rect: Rect2, only: Array[DecorationDef] = []) -> Array[Placed]:
	var result: Array[Placed] = []
	var bm: BiomeMap.Result = out.biome_map
	if bm == null or out.height == null or bm.ids.is_empty():
		return result
	var seed_value: int = out.seed_value
	var depth_bands: DepthBands = load(BANDS_PATH) as DepthBands
	var deepest: float = 0.0
	var banded: bool = false
	for d: DecorationDef in registry.entries():
		banded = banded or not d.bands.is_empty()
	if banded:
		for h: float in out.height.data:
			deepest = maxf(deepest, -h)
	var has_classes: bool = out.landform_classes.size() == out.height.size()
	var filtered: bool = not only.is_empty()
	for def: DecorationDef in registry.entries():
		if filtered and not only.has(def):
			continue
		var slots: Array[int] = []
		for b: StringName in def.biomes:
			var s: int = bm.ids.find(b)
			if s >= 0:
				slots.append(s)
		if slots.is_empty():
			continue
		var key: int = String(def.id).hash()
		for p: Vector3 in PlacementSampler.points(seed_value, key, def.density, def.clustering, rect):
			var cell: Vector2i = out.height.world_to_cell(p.x, p.y)
			var cls: StringName = &""
			if has_classes:
				cls = LandformClasses.NAMES[out.landform_classes[out.height.index(cell.x, cell.y)]]
			var y: float = out.height.sample(p.x, p.y)
			var slope: float = BiomeMap.slope_deg(out.height, cell.x, cell.y)
			var chance: float = 0.0
			for s: int in slots:
				var id: StringName = bm.ids[s]
				if def.fits(id, cls, slope, -y, depth_bands, deepest):
					chance += bm.weight_at(cell.x, cell.y, s)
			if p.z >= chance:
				continue
			var placed: Placed = _make(out.height, def, seed_value, key, p, y, depth_bands, deepest)
			if not def.is_biotic():
				placed.silt = silt_at(bm, cell.x, cell.y)
			result.append(placed)
	var tpl: DecorationDef = VentPlacer.template(registry)
	if not filtered or (tpl != null and only.has(tpl)):
		result.append_array(VentPlacer.place(out, registry, rect))
	return result


static func _make(height: TerrainGrid, def: DecorationDef, seed_value: int, key: int, p: Vector3, y: float,
		depth_bands: DepthBands = null, deepest: float = 0.0) -> Placed:
	var qx: int = int(round(p.x * 100.0))
	var qz: int = int(round(p.y * 100.0))
	var e: float = height.cell_m * 0.5
	var normal: Vector3 = Vector3(height.sample(p.x - e, p.y) - height.sample(p.x + e, p.y), 2.0 * e,
			height.sample(p.x, p.y - e) - height.sample(p.x, p.y + e)).normalized()
	if not def.align_to_normal:
		normal = Vector3.UP
	if def.tilt_max_deg > 0.0:
		var axis: Vector3 = normal.cross(Vector3.RIGHT if absf(normal.x) < 0.9 else Vector3.FORWARD).normalized()
		axis = axis.rotated(normal, PlacementSampler.unit(seed_value, key, qx, qz) * TAU)
		normal = normal.rotated(axis, deg_to_rad(def.tilt_max_deg * PlacementSampler.unit(seed_value, key, qx, qz + 1)))
	var basis: Basis = Basis(Quaternion(Vector3.UP, normal))
	if def.random_yaw:
		basis = basis * Basis(Vector3.UP, PlacementSampler.unit(seed_value, key, qx + 1, qz) * TAU)
	var sc: float = def.scale_for(PlacementSampler.unit(seed_value, key, qx + 1, qz + 1))
	var placed: Placed = Placed.new()
	placed.def = def
	var n: int = def.scene_count()
	if n > 1:
		placed.variant = mini(int(PlacementSampler.unit(seed_value, key, qx + 2, qz) * n), n - 1)
	var origin: Vector3 = Vector3(p.x, y, p.y) - basis.y * (def.burial_depth * sc)
	if def.is_biotic() and def.habitat == DecorationDef.Habitat.DEMERSAL:
		placed.lift = DecorationDef.DEMERSAL_LIFT_M * PlacementSampler.unit(seed_value, key, qx + 2, qz + 1)
		origin.y += placed.lift
	elif def.is_biotic() and def.habitat == DecorationDef.Habitat.PELAGIC:
		origin.y = -def.pelagic_depth(-y, PlacementSampler.unit(seed_value, key, qx + 3, qz), depth_bands, deepest)
		placed.keep_y = true
	placed.transform = Transform3D(basis.scaled(Vector3.ONE * sc), origin)
	return placed
