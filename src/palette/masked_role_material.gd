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


## Re-reads the roles and the palette. Called when a setting or the palette changes.
func apply() -> void:
	_last = _derive()
	set_shader_parameter(&"role_albedo", _last[0])
	set_shader_parameter(&"role_emission", _last[1])
	set_shader_parameter(&"role_finish", _last[2])
	set_shader_parameter(&"mask_a", mask_a)
	set_shader_parameter(&"mask_b", mask_b)
	set_shader_parameter(&"baked_normal", baked_normal)
	set_shader_parameter(&"normal_strength", normal_strength)


## Colour, emission and finish of every class, as the shader takes them.
func _derive() -> Array:
	var albedo: PackedColorArray = PackedColorArray()
	var emission: PackedColorArray = PackedColorArray()
	var finish: PackedVector4Array = PackedVector4Array()
	for i: int in range(MAX_ROLES):
		albedo.append(class_color(i))
		emission.append(class_emission(i))
		var f: Vector3 = class_finish(i)
		finish.append(Vector4(f.x, f.y, f.z, 0.0))
	return [albedo, emission, finish]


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
