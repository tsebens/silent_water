@tool
class_name TexturedRoleMaterial
extends ShaderMaterial
## A shared material for one interior colour role that carries a surface texture (docs/palette.md, "Textured
## roles"). Colour comes from the palette by swatch name exactly as in [RoleMaterial], so a swatch edit reaches every
## surface with the role; the textures (made by tools/interior_textures) carry no colour. `textured_role.gdshader`
## maps detail, normal and roughness triplanar in world space at [member grain_scale], and blends toward the worn
## variant by the wear at the point: the weight baked into the mesh's COLOR_0 (scaled by [member wear_gain]) where
## the mesh has one, and [member wear], a uniform per-role amount, where it does not ([method wear_at] is the same rule).
## Roles live in `res://assets/palette/roles/<role>.tres` beside the others.

const SHADER: Shader = preload("res://src/palette/shaders/textured_role.gdshader")

## Projection planes sampled per fragment (the two strongest of the three), and maps per plane.
const PLANES: int = 2
const MAPS: int = 3

static var _variants: Dictionary = {}

## Paint swatch for the surface colour.
@export var swatch: StringName = &"":
	set(v):
		swatch = v
		apply()
## Light swatch the surface emits; empty for a surface that does not glow.
@export var glow: StringName = &"":
	set(v):
		glow = v
		apply()
## Opacity of the surface colour. Below 1 turns on alpha transparency.
@export_range(0.0, 1.0) var opacity: float = 1.0:
	set(v):
		opacity = v
		apply()
@export_range(0.0, 1.0) var roughness: float = 1.0:
	set(v):
		roughness = v
		apply()
@export_range(0.0, 1.0) var metallic: float = 0.0:
	set(v):
		metallic = v
		apply()
@export_range(0.0, 1.0) var metallic_specular: float = 0.5:
	set(v):
		metallic_specular = v
		apply()
@export var emission_energy_multiplier: float = 1.0:
	set(v):
		emission_energy_multiplier = v
		apply()
@export var detail: Texture2D:
	set(v):
		detail = v
		apply()
@export var normal: Texture2D:
	set(v):
		normal = v
		apply()
@export var roughness_map: Texture2D:
	set(v):
		roughness_map = v
		apply()
@export var worn_detail: Texture2D:
	set(v):
		worn_detail = v
		apply()
@export var worn_normal: Texture2D:
	set(v):
		worn_normal = v
		apply()
@export var worn_roughness_map: Texture2D:
	set(v):
		worn_roughness_map = v
		apply()
## Metres per texture repeat.
@export_range(0.001, 100.0, 0.001, "or_greater") var grain_scale: float = 1.0:
	set(v):
		grain_scale = v
		apply()
## How far the surface is toward the worn variant: 0 as built, 1 fully worn.
@export_range(0.0, 1.0) var wear: float = 0.0:
	set(v):
		wear = v
		apply()
## Scales a baked wear weight for this role: control frames carry the most wear, hull walls the least.
@export_range(0.0, 1.0) var wear_gain: float = 1.0:
	set(v):
		wear_gain = v
		apply()
## True where meshes using this role carry a baked wear weight in COLOR_0 (the hull's deck, walls and control frames).
## It selects the shader permutation that blends toward the worn maps; false samples one map set only.
@export var baked_wear: bool = false:
	set(v):
		baked_wear = v
		apply()
## Extra wear on a crease, derived in the shader from smooth normals (the edge term); 0 turns it off.
@export_range(0.0, 1.0) var edge_wear: float = 0.0:
	set(v):
		edge_wear = v
		apply()
@export_range(0.0, 1.0) var detail_strength: float = 1.0:
	set(v):
		detail_strength = v
		apply()
@export_range(0.0, 2.0) var normal_strength: float = 1.0:
	set(v):
		normal_strength = v
		apply()
@export_range(0.0, 1.0) var roughness_strength: float = 1.0:
	set(v):
		roughness_strength = v
		apply()


func _init() -> void:
	var pal: Palette = Palette.main()
	if pal != null and not pal.changed.is_connected(apply):
		pal.changed.connect(apply)
	apply()


## Everything this material computes is derived from its settings and the palette, never stored.
func _validate_property(property: Dictionary) -> void:
	var n: String = String(property["name"])
	if n == "shader" or n.begins_with("shader_parameter/"):
		property["usage"] = int(property["usage"]) & ~PROPERTY_USAGE_STORAGE


## The shared material for a role, or null if it is not a textured role.
static func lookup(role: String) -> TexturedRoleMaterial:
	return RoleMaterial.lookup_any(role) as TexturedRoleMaterial


## The role this material is (its file name), or "" for one not saved as a role.
func role_name() -> String:
	return resource_path.get_file().get_basename() if resource_path.begins_with(RoleMaterial.ROLES_DIR) else ""


## The wear the shader uses where a mesh's vertex colour is `vertex_color`: the baked weight (red, scaled by
## [member wear_gain]) when alpha is below 0.5, the uniform [member wear] when the mesh has no COLOR_0 (Godot reads
## it as opaque white). Mirrors `wear_here` in `textured_role.gdshader` apart from the crease term.
func wear_at(vertex_color: Color) -> float:
	if vertex_color.a < 0.5:
		return clampf(vertex_color.r * wear_gain, 0.0, 1.0)
	return wear


## The shader permutation for a role: `blend` samples both map sets and blends by the wear at the point.
static func shader_for(translucent: bool, blend: bool = false) -> Shader:
	var key: int = (1 if translucent else 0) | (2 if blend else 0)
	if key == 0:
		return SHADER
	if not _variants.has(key):
		var sh: Shader = Shader.new()
		var code: String = SHADER.code
		if blend:
			code = code.replace("// DEFINE_HOOK", "#define WEAR_BLEND")
		if translucent:
			code = code.replace("// OPACITY_HOOK", "ALPHA = opacity;")
		sh.code = code
		_variants[key] = sh
	return _variants[key]


## Whether this material samples both map sets and blends by wear (a baked weight or the crease term can vary it).
func blends_wear() -> bool:
	return baked_wear or edge_wear > 0.0


## Texture samples per fragment: planes x maps, doubled where the worn set is blended in.
func sample_count() -> int:
	return PLANES * MAPS * (2 if blends_wear() else 1)


## Re-reads the palette. Called when a setting changes and whenever the palette changes.
func apply() -> void:
	var pal: Palette = Palette.main()
	if pal == null:
		return
	var want: Shader = shader_for(opacity < 1.0, blends_wear())
	if shader != want:
		shader = want
	var base: Color = pal.color(swatch) if swatch != &"" else Color.BLACK
	set_shader_parameter(&"albedo", Color(base, opacity))
	set_shader_parameter(&"opacity", opacity)
	set_shader_parameter(&"roughness", roughness)
	set_shader_parameter(&"metallic", metallic)
	set_shader_parameter(&"specular", metallic_specular)
	set_shader_parameter(&"emissive", glow != &"")
	if glow != &"":
		set_shader_parameter(&"emission", pal.color(glow))
	set_shader_parameter(&"emission_energy", emission_energy_multiplier)
	# Uniform wear reads one set: the worn maps stand in for the base where the role is more worn than not.
	var worn_set: bool = not blends_wear() and wear >= 0.5
	set_shader_parameter(&"detail_map", worn_detail if worn_set and worn_detail != null else detail)
	set_shader_parameter(&"normal_map", worn_normal if worn_set and worn_normal != null else normal)
	set_shader_parameter(&"roughness_map", worn_roughness_map if worn_set and worn_roughness_map != null else roughness_map)
	set_shader_parameter(&"worn_detail_map", worn_detail)
	set_shader_parameter(&"worn_normal_map", worn_normal)
	set_shader_parameter(&"worn_roughness_map", worn_roughness_map)
	set_shader_parameter(&"grain_scale", grain_scale)
	set_shader_parameter(&"wear", wear)
	set_shader_parameter(&"wear_gain", wear_gain)
	set_shader_parameter(&"edge_wear", edge_wear)
	set_shader_parameter(&"detail_strength", detail_strength)
	set_shader_parameter(&"normal_strength", normal_strength)
	set_shader_parameter(&"roughness_strength", roughness_strength)
