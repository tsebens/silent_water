class_name BiomeGround
extends RefCounted
## The biomes' say on the bare ground (#2333), per 10 m cell: each [BiomeDef]'s layer bias, tint and ripple strength,
## weighted by the biome's share of the cell ([BiomeMap]), so where biomes interleave their ground does too.
## [TerrainDetailTile] reads it bilinearly per vertex: the bias scales the layer weights, and the look (tint and ripple)
## goes to the tile mesh's vertex colour for the terrain shader. Static; the defs are read once.
## The generator never reads the palette: scene code resolves each biome's tint swatch ([method tints] is handed the
## swatch colours by [TerrainSite]) and passes the colours in, keyed by biome id.

## Floats per cell: five layer multipliers, then tint red, green, blue, then ripple strength.
const CH: int = 9
const BIAS: int = 0
const TINT: int = 5
const RIPPLE: int = 8
## Floats per vertex of [member TerrainDetailTile.Tile.ground]: tint red, green, blue, ripple strength.
const LOOK: int = 4

static var _defs: Dictionary = {}


## Every [BiomeDef] by id, loaded once.
static func defs() -> Dictionary:
	if _defs.is_empty():
		for b: BiomeDef in BiomeMap.load_defs():
			_defs[b.id] = b
	return _defs


## Each biome's tint swatch name by id, for the scene code that resolves them; biomes without one are left out.
static func tint_swatches() -> Dictionary:
	var out: Dictionary = {}
	for id: StringName in defs():
		var d: BiomeDef = defs()[id]
		if d.ground_tint != &"":
			out[id] = d.ground_tint
	return out


## One biome's [constant CH] floats. [param tints] maps biome id to its tint colour; a biome missing from it is neutral.
static func of(def: BiomeDef, tints: Dictionary) -> PackedFloat32Array:
	var v: PackedFloat32Array = neutral()
	if def == null:
		return v
	for q: int in range(mini(def.layer_bias.size(), TerrainLayerWeights.COUNT)):
		v[BIAS + q] = maxf(def.layer_bias[q], 0.0)
	if tints.get(def.id) is Color:
		var c: Color = tints[def.id]
		v[TINT] = c.r
		v[TINT + 1] = c.g
		v[TINT + 2] = c.b
	v[RIPPLE] = clampf(def.ripple_strength, 0.0, 1.0)
	return v


## The neutral cell: no bias, white tint, full ripples.
static func neutral() -> PackedFloat32Array:
	var v: PackedFloat32Array = PackedFloat32Array()
	v.resize(CH)
	v.fill(1.0)
	return v


## [constant CH] floats per cell of [param bm], each biome's values weighted by its share of the cell. Biomes the
## defs do not know count as neutral.
static func blend(bm: BiomeMap.Result, by_id: Dictionary, tints: Dictionary) -> PackedFloat32Array:
	var slots: int = bm.ids.size()
	var per: Array[PackedFloat32Array] = []
	for s: int in range(slots):
		per.append(of(by_id.get(bm.ids[s]) as BiomeDef, tints))
	var cells: int = bm.nx * bm.nz
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(cells * CH)
	for k: int in range(cells):
		var total: float = 0.0
		var acc: PackedFloat32Array = PackedFloat32Array()
		acc.resize(CH)
		for s: int in range(slots):
			var w: float = bm.weights[k * slots + s]
			if w <= 0.0:
				continue
			total += w
			var v: PackedFloat32Array = per[s]
			for q: int in range(CH):
				acc[q] += w * v[q]
		var b: int = k * CH
		for q: int in range(CH):
			out[b + q] = acc[q] / total if total > 0.0 else 1.0
	return out
