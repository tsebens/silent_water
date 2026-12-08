@tool
class_name WorldRoleMaterial
extends ShaderMaterial
## A shared material for one colour role of the world outside the sub: fish, octopus, anemone, concrete and
## infrastructure, terrain (docs/palette.md). It takes its colours from the palette by swatch name exactly like
## [RoleMaterial], so assets name roles and a swatch edit reaches every surface. What differs is the light: the sun
## reaches a world surface through the water above it, so `world_role.gdshader` multiplies directional light by
## `absorb(depth of the fragment)` (water_light.gdshaderinc, mirrored by [WaterLight]). Spot and omni lights are
## untouched; environment ambient is off and the preset's ambient takes its place, absorbed the same way. Interior
## roles stay [RoleMaterial]. Roles live in `res://assets/palette/roles/<role>.tres` next to the interior ones.

const SHADER: Shader = preload("res://src/palette/shaders/world_role.gdshader")
## Names of the shader globals this material reads; [SurfaceLighting] sets them every frame.
const DEPTH_ROW: StringName = &"world_depth_row"
const AMBIENT: StringName = &"world_ambient"
## Light layer of everything outside the sub. The sun lights only this layer, so it never lights the cabin at depth.
const WORLD_LAYER: int = 2

static var _variants: Dictionary = {}

## Paint swatch for the surface colour.
@export var swatch: StringName = &"":
	set(v):
		swatch = v
		apply()
## Light swatch the surface emits; empty for a surface that does not glow. Brightness is
## [member emission_energy_multiplier]. Emission is not absorbed: a lamp is its own light.
@export var glow: StringName = &"":
	set(v):
		glow = v
		apply()
## A second paint swatch drawn as diagonal stripes with [member swatch].
@export var stripe: StringName = &"":
	set(v):
		stripe = v
		apply()
## Width of one stripe (m) when [member stripe] is set.
@export var stripe_width: float = 0.05:
	set(v):
		stripe_width = v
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
## Multiplies the surface colour with the mesh's vertex colours (terrain). With no swatch the surface colour is white,
## so the vertex colours are the colour.
@export var vertex_color: bool = false:
	set(v):
		vertex_color = v
		apply()
## The surface colour scaled by this factor (a fin a shade darker than its body).
@export var shade: float = 1.0:
	set(v):
		shade = v
		apply()
## Draw both faces (thin fins).
@export var double_sided: bool = false:
	set(v):
		double_sided = v
		apply()
## Optional detail, normal and roughness textures, shared between roles. None: the role renders as a flat colour.
@export var surface: RoleSurface = null:
	set(v):
		if surface != null and surface.changed.is_connected(apply):
			surface.changed.disconnect(apply)
		surface = v
		if surface != null:
			surface.changed.connect(apply)
		apply()

## How the pattern's mask is made.
enum MaskMode { TEXTURE, GRADIENT, PRODUCT }

## A second paint swatch the mask blends [member swatch] toward. Empty: no pattern.
@export var pattern: StringName = &"":
	set(v):
		pattern = v
		apply()
## Where the mask comes from: the surface's mask texture, a gradient along a rest-pose axis, or both multiplied.
## The texture modes need a [member surface] with a mask; without one the pattern is off.
@export var mask_mode: MaskMode = MaskMode.TEXTURE:
	set(v):
		mask_mode = v
		apply()
## Slope of the mask around [member pattern_threshold]: low is soft mottling, high is hard spots.
@export_range(0.0, 20.0) var pattern_contrast: float = 1.0:
	set(v):
		pattern_contrast = v
		apply()
## Mask value at which the blend is half way.
@export_range(0.0, 1.0) var pattern_threshold: float = 0.5:
	set(v):
		pattern_threshold = v
		apply()
## Gradient direction in rest-pose space (countershading: the axis points from belly to back).
@export var gradient_axis: Vector3 = Vector3.UP:
	set(v):
		gradient_axis = v
		apply()
## Distance (m) along the axis where the gradient is half way.
@export var gradient_offset: float = 0.0:
	set(v):
		gradient_offset = v
		apply()
## Distance (m) over which the gradient fades, either side of the offset.
@export_range(0.0, 10.0, 0.001, "or_greater") var gradient_softness: float = 0.1:
	set(v):
		gradient_softness = v
		apply()


func _init() -> void:
	var pal: Palette = Palette.main()
	if pal != null and not pal.changed.is_connected(apply):
		pal.changed.connect(apply)
	apply()


## Everything this material computes is derived from the swatch names, never stored.
func _validate_property(property: Dictionary) -> void:
	var n: String = String(property["name"])
	if n == "shader" or n.begins_with("shader_parameter/"):
		property["usage"] = int(property["usage"]) & ~PROPERTY_USAGE_STORAGE


## The shared material for a world role, or null if there is no such world role.
static func lookup(role: String) -> WorldRoleMaterial:
	return RoleMaterial.lookup_any(role) as WorldRoleMaterial


## The role this material is (its file name), or "" for one not saved as a role.
func role_name() -> String:
	return resource_path.get_file().get_basename() if resource_path.begins_with(RoleMaterial.ROLES_DIR) else ""


## The shader for a combination of render modes. The base shader is used as it is when neither applies.
static func shader_for(two_sided: bool, translucent: bool) -> Shader:
	if not two_sided and not translucent:
		return SHADER
	var key: int = (1 if two_sided else 0) | (2 if translucent else 0)
	if not _variants.has(key):
		var s: Shader = Shader.new()
		var code: String = SHADER.code
		if two_sided:
			code = code.replace("; // RENDER_MODES", ", cull_disabled;")
		if translucent:
			code = code.replace("// ALPHA_HOOK", "ALPHA = base.a * opacity;")
		s.code = code
		_variants[key] = s
	return _variants[key] as Shader


## Re-reads the palette. Called when a setting changes and whenever the palette changes.
func apply() -> void:
	var pal: Palette = Palette.main()
	if pal == null:
		return
	var want: Shader = shader_for(double_sided, opacity < 1.0)
	if shader != want:
		shader = want
	var base: Color = pal.color(swatch) if swatch != &"" else (Color.WHITE if vertex_color else Color.BLACK)
	var second: Color = pal.color(stripe) if stripe != &"" else base
	base = Color(base.r * shade, base.g * shade, base.b * shade, opacity)
	second = Color(second.r * shade, second.g * shade, second.b * shade, opacity)
	set_shader_parameter(&"albedo", base)
	set_shader_parameter(&"stripe_albedo", second)
	set_shader_parameter(&"stripe_period", stripe_width * 2.0 if stripe != &"" else 0.0)
	set_shader_parameter(&"vertex_colors", vertex_color)
	set_shader_parameter(&"roughness", roughness)
	set_shader_parameter(&"metallic", metallic)
	set_shader_parameter(&"specular", metallic_specular)
	set_shader_parameter(&"opacity", opacity)
	set_shader_parameter(&"emissive", glow != &"")
	if glow != &"":
		set_shader_parameter(&"emission", pal.color(glow))
	set_shader_parameter(&"emission_energy", emission_energy_multiplier)
	_apply_surface()
	_apply_pattern(pal)


## Sets the surface's parameters, or clears them so a role without one has exactly the base parameters.
func _apply_surface() -> void:
	var names: Array[StringName] = [&"use_surface", &"surface_detail", &"surface_normal", &"surface_roughness",
		&"surface_tiling", &"detail_strength", &"normal_strength", &"roughness_strength", &"surface_axis"]
	if surface == null:
		for n: StringName in names:
			set_shader_parameter(n, null)
		return
	set_shader_parameter(&"use_surface", true)
	set_shader_parameter(&"surface_detail", surface.detail)
	set_shader_parameter(&"surface_normal", surface.normal)
	set_shader_parameter(&"surface_roughness", surface.roughness)
	set_shader_parameter(&"surface_tiling", surface.tiling)
	set_shader_parameter(&"detail_strength", surface.detail_strength)
	set_shader_parameter(&"normal_strength", surface.normal_strength)
	set_shader_parameter(&"roughness_strength", surface.roughness_strength)
	if surface.orientation == RoleSurface.Direction.NONE:
		set_shader_parameter(&"surface_axis", null)
	else:
		set_shader_parameter(&"surface_axis", surface.orientation_axis())


## True when the pattern has what its mask mode needs.
func pattern_active() -> bool:
	if pattern == &"":
		return false
	return mask_mode == MaskMode.GRADIENT or (surface != null and surface.mask != null)


## Sets the pattern's parameters, or clears them so a role without one has exactly the base parameters.
func _apply_pattern(pal: Palette) -> void:
	var names: Array[StringName] = [&"use_pattern", &"pattern_albedo", &"pattern_mode", &"surface_mask",
		&"pattern_contrast", &"pattern_threshold", &"pattern_axis", &"pattern_offset", &"pattern_softness"]
	if not pattern_active():
		for n: StringName in names:
			set_shader_parameter(n, null)
		return
	var c: Color = pal.color(pattern)
	set_shader_parameter(&"use_pattern", true)
	set_shader_parameter(&"pattern_albedo", Color(c.r * shade, c.g * shade, c.b * shade, opacity))
	set_shader_parameter(&"pattern_mode", int(mask_mode))
	set_shader_parameter(&"surface_mask", surface.mask if surface != null else null)
	set_shader_parameter(&"pattern_contrast", pattern_contrast)
	set_shader_parameter(&"pattern_threshold", pattern_threshold)
	set_shader_parameter(&"pattern_axis", gradient_axis)
	set_shader_parameter(&"pattern_offset", gradient_offset)
	set_shader_parameter(&"pattern_softness", gradient_softness)
	if surface != null:
		set_shader_parameter(&"surface_tiling", surface.tiling)


## The [RoleMaterial] this one replaced: same swatches and finish, no absorption. What it renders as at depth 0.
func equivalent() -> RoleMaterial:
	var m: RoleMaterial = RoleMaterial.new()
	m.swatch = swatch
	m.glow = glow
	m.stripe = stripe
	m.stripe_width = stripe_width
	m.opacity = opacity
	m.roughness = roughness
	m.metallic = metallic
	m.metallic_specular = metallic_specular
	m.emission_energy_multiplier = emission_energy_multiplier
	m.vertex_color_use_as_albedo = vertex_color
	m.cull_mode = BaseMaterial3D.CULL_DISABLED if double_sided else BaseMaterial3D.CULL_BACK
	return m


## A world material for code that builds a surface (terrain, creatures): the role's finish with a swatch.
static func make(swatch_name: StringName, roughness_value: float = 1.0) -> WorldRoleMaterial:
	var m: WorldRoleMaterial = WorldRoleMaterial.new()
	m.swatch = swatch_name
	m.roughness = roughness_value
	return m


## World height of a point in render space, given the world y row of the sub pose.
static func fragment_world_y(row: Vector4, render_pos: Vector3) -> float:
	return Vector3(row.x, row.y, row.z).dot(render_pos) + row.w


## Depth below the physics surface (y = 0) of a point in render space; what the shader's `depth_m` is.
static func fragment_depth(row: Vector4, render_pos: Vector3) -> float:
	return -fragment_world_y(row, render_pos)


## Light a surface at `depth_m` receives from a light of colour times energy `light`, per channel: the sun's is
## absorbed, a spot or omni light's is not. Mirrors `light()` in world_role.gdshader.
static func received(light: Vector3, depth_m: float, directional: bool) -> Vector3:
	return light * WaterLight.absorb(depth_m) if directional else light


## The ambient a surface at `depth_m` gets from the preset's ambient colour times energy.
static func ambient_at(ambient: Vector3, depth_m: float) -> Vector3:
	return ambient * WaterLight.absorb(depth_m)


## Puts `node` and everything below it on the world light layer (the sun's light cull mask), so the sun lights it and
## not the cabin.
static func mark_world(node: Node) -> void:
	var vi: VisualInstance3D = node as VisualInstance3D
	if vi != null:
		vi.layers |= WORLD_LAYER
	for child: Node in node.get_children():
		mark_world(child)
