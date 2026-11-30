class_name VentPlacer
extends RefCounted
## Places the active vents: exactly one mound with an active chimney cluster at each point of
## [member TerrainOutput.vents], so what gameplay reads and what the player sees agree. The entry is the registry's
## [constant ACTIVE_ID] def, which has no biomes and so is never scattered; this is the only place that puts it down.
## Pure and deterministic: a function of the seed and the vent position.

const ACTIVE_ID: StringName = &"vent_active"
const VARIANTS: int = 8
const SCENE_FORMAT: String = "res://assets/decorations/vents/vent_active_%02d.tscn"

## Per-variant defs copied from the registry's template, so a tile batches each shape separately.
static var _variants: Dictionary = {}


static func template(registry: DecorationRegistry) -> DecorationDef:
	for d: DecorationDef in registry.entries():
		if d.id == ACTIVE_ID:
			return d
	return null


## One [Decorator.Placed] per vent inside [param rect] (world x, z; half-open).
static func place(out: TerrainOutput, registry: DecorationRegistry, rect: Rect2) -> Array[Decorator.Placed]:
	var result: Array[Decorator.Placed] = []
	var tpl: DecorationDef = template(registry)
	if tpl == null or out.height == null:
		return result
	var key: int = String(ACTIVE_ID).hash()
	for v: Vector3 in out.vents:
		if not rect.has_point(Vector2(v.x, v.y)) or v.x >= rect.end.x or v.y >= rect.end.y:
			continue
		var qx: int = int(round(v.x * 100.0))
		var qz: int = int(round(v.y * 100.0))
		var variant: int = int(PlacementSampler.unit(out.seed_value, key, qx, qz) * VARIANTS) % VARIANTS
		var sc: float = lerpf(tpl.scale_range.x, tpl.scale_range.y, PlacementSampler.unit(out.seed_value, key, qx + 1, qz + 1))
		var basis: Basis = Basis(Vector3.UP, PlacementSampler.unit(out.seed_value, key, qx + 1, qz) * TAU)
		var placed: Decorator.Placed = Decorator.Placed.new()
		placed.def = _variant_def(tpl, variant)
		placed.transform = Transform3D(basis.scaled(Vector3.ONE * sc),
				Vector3(v.x, v.z, v.y) - Vector3.UP * (tpl.burial_depth * sc))
		result.append(placed)
	return result


static func _variant_def(tpl: DecorationDef, variant: int) -> DecorationDef:
	var k: String = "%d_%d" % [tpl.get_instance_id(), variant]
	if _variants.has(k):
		return _variants[k]
	var d: DecorationDef = tpl.duplicate() as DecorationDef
	var scene: PackedScene = load(SCENE_FORMAT % variant) as PackedScene
	if scene != null:
		d.scene = scene
	_variants[k] = d
	return d
