@tool
class_name MaskedRoleMaterial
extends ShaderMaterial
## Several palette roles on one mesh, placed by mask textures (docs/palette.md, "Masked roles"). For a model that
## arrives with painted colour (an image-to-3D mesh): the painted texture is split into masks, one per material class,
## and each class is given a role here. Every class takes its swatch, roughness, metallic and glow from its role, so
## the look is the palette's and the role files'. A swatch edit reaches the model at once. A role's finish is read when
## this material loads, when the palette or a setting here changes, on [method apply], and every frame in the editor
## (so tuning a role in the Inspector shows live). The masks and the shader carry no colour, and this material sets
## none of its own: what it passes to the shader is always re-derived from the roles and the palette.
## Wear follows the shared wear shader's rule and knobs (`wear_blend.gdshader`): where the baked [member edge_map]
## is high and [member ao_map] is open, a class blends toward [member worn_role]'s swatch and finish, by that class's
## entry in [member wear_gains]. Without a worn role the wear is off.
## [member roles][0] is the base, used wherever the masks are empty; 1 to 3 read [member mask_a]'s red, green and
## blue; 4 to 6 read [member mask_b]'s. An empty or unknown role name draws black.

const SHADER: Shader = preload("res://src/palette/shaders/masked_role.gdshader")
## The base role plus six masked roles: two RGB masks. Mirrors `ROLES` in the shader.
const MAX_ROLES: int = 7

## Role names by class: the base first, then mask_a red, green, blue, then mask_b red, green, blue.
@export var roles: Array[StringName] = []:
	set(v):
		roles = v
		apply()
## Where roles 1 to 3 sit (red, green, blue), in the mesh's UVs.
@export var mask_a: Texture2D:
	set(v):
		mask_a = v
		apply()
## Where roles 4 to 6 sit (red, green, blue), in the mesh's UVs.
@export var mask_b: Texture2D:
	set(v):
		mask_b = v
		apply()
## Tangent-space normal map baked from the high-poly source.
@export var baked_normal: Texture2D:
	set(v):
		baked_normal = v
		apply()
@export_range(0.0, 2.0) var normal_strength: float = 1.0:
	set(v):
		normal_strength = v
		apply()

@export_group("Wear")
## The surface a class wears through to (bare metal under paint): its swatch and finish. Empty turns wear off.
@export var worn_role: StringName = &"":
	set(v):
		worn_role = v
		apply()
## How much each class wears, by class index, 0 (never: rubber, glass, lamps) to 1. A class past the list wears fully.
@export var wear_gains: Array[float] = []:
	set(v):
		wear_gains = v
		apply()
## Baked ambient occlusion: 1 open, 0 enclosed. It shades the surface and holds wear back.
@export var ao_map: Texture2D:
	set(v):
		ao_map = v
		apply()
## Baked edge mask: 0 on open faces, 1 on outside edges and corners.
@export var edge_map: Texture2D:
	set(v):
		edge_map = v
		apply()
## Edge-map value where wear starts.
@export_range(0.0, 1.0) var edge_lo: float = 0.15:
	set(v):
		edge_lo = v
		apply()
## Edge-map value where wear is full.
@export_range(0.0, 1.0) var edge_hi: float = 0.55:
	set(v):
		edge_hi = v
		apply()
@export_range(0.0, 1.0) var edge_strength: float = 1.0:
	set(v):
		edge_strength = v
		apply()
## Wear everywhere, before edges.
@export_range(0.0, 1.0) var base_wear: float = 0.0:
	set(v):
		base_wear = v
		apply()
## How far occlusion holds wear back.
@export_range(0.0, 1.0) var ao_protects: float = 0.6:
	set(v):
		ao_protects = v
		apply()
## How much the baked occlusion darkens the surface colour.
@export_range(0.0, 1.0) var ao_darken: float = 0.5:
	set(v):
		ao_darken = v
		apply()
## Optional greyscale noise that makes the wear patchy.
@export var breakup: Texture2D:
	set(v):
		breakup = v
		apply()
## Breakup repeats per UV unit.
@export var breakup_scale: float = 10.0:
	set(v):
		breakup_scale = v
		apply()
@export_range(0.0, 1.0) var breakup_strength: float = 0.0:
	set(v):
		breakup_strength = v
		apply()
## Debug: draw the wear in grey.
@export var show_mask: bool = false:
	set(v):
		show_mask = v
		apply()

var _last: Array = []


func _init() -> void:
	shader = SHADER
	var pal: Palette = Palette.main()
	if pal != null and not pal.changed.is_connected(apply):
		pal.changed.connect(apply)
	if Engine.is_editor_hint() and not RenderingServer.frame_pre_draw.is_connected(_refresh):
		RenderingServer.frame_pre_draw.connect(_refresh)
	apply()


## Everything this material computes is derived from its settings, the roles and the palette, never stored.
func _validate_property(property: Dictionary) -> void:
	var n: String = String(property["name"])
	if n == "shader" or n.begins_with("shader_parameter/"):
		property["usage"] = int(property["usage"]) & ~PROPERTY_USAGE_STORAGE


## The role material for class `index`, or null where the class has no role or the role does not exist.
func role_material(index: int) -> Material:
	if index < 0 or index >= roles.size():
		return null
	return RoleMaterial.lookup_any(String(roles[index]))


## The colour class `index` draws: its role's swatch, or black without one.
func class_color(index: int) -> Color:
	var pal: Palette = Palette.main()
	var m: Material = role_material(index)
	if pal == null or m == null:
		return Color.BLACK
	var swatch: StringName = _name_of(m, &"swatch")
	return Color(pal.color(swatch), 1.0) if swatch != &"" else Color.BLACK


## What class `index` emits: its role's glow swatch times the role's emission energy, or black.
func class_emission(index: int) -> Color:
	var pal: Palette = Palette.main()
	var m: Material = role_material(index)
	if pal == null or m == null:
		return Color.BLACK
	var glow: StringName = _name_of(m, &"glow")
	if glow == &"":
		return Color.BLACK
	var c: Color = pal.color(glow) * _number_of(m, &"emission_energy_multiplier", 1.0)
	return Color(c.r, c.g, c.b, 1.0)


## Roughness, metallic and specular of class `index`, from its role (a role's opacity is not used: every class is
## opaque).
func class_finish(index: int) -> Vector3:
	var m: Material = role_material(index)
	if m == null:
		return Vector3(1.0, 0.0, 0.5)
	return Vector3(_number_of(m, &"roughness", 1.0), _number_of(m, &"metallic", 0.0),
		_number_of(m, &"metallic_specular", 0.5))


## How much class `index` wears: its entry in [member wear_gains], or fully for a class past the list.
func class_wear(index: int) -> float:
	return clampf(wear_gains[index], 0.0, 1.0) if index >= 0 and index < wear_gains.size() else 1.0


## The worn role's material, or null where wear is off or the role does not exist.
func worn_material() -> Material:
	return RoleMaterial.lookup_any(String(worn_role))


## The colour a fully worn surface draws: the worn role's swatch, or black without one.
func worn_color() -> Color:
	var pal: Palette = Palette.main()
	var m: Material = worn_material()
	if pal == null or m == null:
		return Color.BLACK
	var swatch: StringName = _name_of(m, &"swatch")
	return Color(pal.color(swatch), 1.0) if swatch != &"" else Color.BLACK


## Roughness, metallic and specular of a fully worn surface, from the worn role.
func worn_finish() -> Vector3:
	var m: Material = worn_material()
	if m == null:
		return Vector3(1.0, 0.0, 0.5)
	return Vector3(_number_of(m, &"roughness", 1.0), _number_of(m, &"metallic", 0.0),
		_number_of(m, &"metallic_specular", 0.5))


## Re-reads the roles and the palette. Called when a setting or the palette changes.
func apply() -> void:
	_last = _derive()
	set_shader_parameter(&"role_albedo", _last[0])
	set_shader_parameter(&"role_emission", _last[1])
	set_shader_parameter(&"role_finish", _last[2])
	set_shader_parameter(&"worn_albedo", _last[3])
	set_shader_parameter(&"worn_finish", _last[4])
	set_shader_parameter(&"wear_enabled", worn_material() != null)
	set_shader_parameter(&"ao_map", ao_map)
	set_shader_parameter(&"edge_map", edge_map)
	set_shader_parameter(&"edge_lo", edge_lo)
	set_shader_parameter(&"edge_hi", edge_hi)
	set_shader_parameter(&"edge_strength", edge_strength)
	set_shader_parameter(&"base_wear", base_wear)
	set_shader_parameter(&"ao_protects", ao_protects)
	set_shader_parameter(&"ao_darken", ao_darken)
	set_shader_parameter(&"breakup", breakup)
	set_shader_parameter(&"breakup_scale", breakup_scale)
	set_shader_parameter(&"breakup_strength", breakup_strength)
	set_shader_parameter(&"show_mask", show_mask)
	set_shader_parameter(&"mask_a", mask_a)
	set_shader_parameter(&"mask_b", mask_b)
	set_shader_parameter(&"baked_normal", baked_normal)
	set_shader_parameter(&"normal_strength", normal_strength)


## Colour, emission and finish (with the wear gain) of every class, then the worn colour and finish, as the shader
## takes them.
func _derive() -> Array:
	var albedo: PackedColorArray = PackedColorArray()
	var emission: PackedColorArray = PackedColorArray()
	var finish: PackedVector4Array = PackedVector4Array()
	for i: int in range(MAX_ROLES):
		albedo.append(class_color(i))
		emission.append(class_emission(i))
		var f: Vector3 = class_finish(i)
		finish.append(Vector4(f.x, f.y, f.z, class_wear(i)))
	var wf: Vector3 = worn_finish()
	return [albedo, emission, finish, worn_color(), Vector4(wf.x, wf.y, wf.z, 0.0)]


## In the editor: a role material does not announce a finish edit, so look once a frame and re-apply on a change.
func _refresh() -> void:
	if _derive() != _last:
		apply()


static func _name_of(m: Material, property: StringName) -> StringName:
	var v: Variant = m.get(property)
	return v as StringName if v is StringName else &""


static func _number_of(m: Material, property: StringName, fallback: float) -> float:
	var v: Variant = m.get(property)
	return float(v) if v is float or v is int else fallback
