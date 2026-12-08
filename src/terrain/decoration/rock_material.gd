class_name RockMaterial
extends ShaderMaterial
## The rock surface (#1880): `rock.gdshader` over one of the three rock swatches ([constant ROLES]). Edge wear lightens
## toward `floor_rock_light`, crevices darken toward `floor_rock_black`, driven by the rock build's COLOR_0 vertex data
## (#1879); silt settles toward `floor_silt` by the amount the decorator gives each instance (#2299). Colours come from
## the palette only. One material per role is shared by every rock ([method for_role]);
## nothing here runs per frame: the palette is re-read only when it changes.

const SHADER: Shader = preload("res://src/terrain/decoration/rock.gdshader")
## The rock roles this material covers: the surface (material) names the rock build writes.
const ROLES: Array[StringName] = [&"floor_rock", &"floor_rock_light", &"floor_rock_black"]
const WORN: StringName = &"floor_rock_light"
const CREVICE: StringName = &"floor_rock_black"
const SILT: StringName = &"floor_silt"
const DEFAULT_WEAR_GAIN: float = 1.0
const DEFAULT_CREVICE_GAIN: float = 1.0
const DEFAULT_GRAIN: float = 0.35
## The vertex wear over which the shader's worn band fades in (its smoothstep edges, before noise).
const WEAR_EDGE: Vector2 = Vector2(0.45, 0.62)

static var _shared: Dictionary = {}

var role: StringName = &"floor_rock"


func _init(for_role_name: StringName = &"floor_rock") -> void:
	role = for_role_name
	shader = SHADER
	var pal: Palette = Palette.main()
	if pal != null and not pal.changed.is_connected(apply):
		pal.changed.connect(apply)
	apply()


## Re-reads the palette. Called on creation and whenever the palette changes.
func apply() -> void:
	var pal: Palette = Palette.main()
	if pal == null:
		return
	set_shader_parameter(&"tint_base", _rgb(pal.color(role)))
	set_shader_parameter(&"tint_worn", _rgb(pal.color(WORN)))
	set_shader_parameter(&"tint_crevice", _rgb(pal.color(CREVICE)))
	set_shader_parameter(&"tint_silt", _rgb(pal.color(SILT)))
	set_shader_parameter(&"wear_gain", DEFAULT_WEAR_GAIN)
	set_shader_parameter(&"crevice_gain", DEFAULT_CREVICE_GAIN)
	set_shader_parameter(&"grain_strength", DEFAULT_GRAIN)


static func _rgb(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)


## The shared material of [param role_name], or null if it is not a rock role.
static func for_role(role_name: StringName) -> RockMaterial:
	if not ROLES.has(role_name):
		return null
	if not _shared.has(role_name) or not is_instance_valid(_shared[role_name]):
		_shared[role_name] = RockMaterial.new(role_name)
	return _shared[role_name]


## [param mesh] with every surface whose material is named for a rock role bound to that role's [RockMaterial]; the mesh itself
## if no surface is one. The copy shares the mesh's data. Done once per scene part, at cache time.
static func bind(mesh: Mesh) -> Mesh:
	var hits: Dictionary = {}
	for i: int in range(mesh.get_surface_count()):
		var mat: Material = mesh.surface_get_material(i)
		if mat == null:
			continue
		var m: RockMaterial = for_role(StringName(mat.resource_name))
		if m != null:
			hits[i] = m
	if hits.is_empty():
		return mesh
	var out: Mesh = mesh.duplicate()
	for i: int in hits:
		out.surface_set_material(i, hits[i] as RockMaterial)
	return out


## The albedo the shader computes without noise or cracks, for the given vertex data (a GDScript mirror of the shader's edge
## and crevice terms, for tests): [param wear] and [param crevice] are COLOR_0's R and G. Wear is a narrow band: the shader
## lightens only where the vertex wear passes [constant WEAR_EDGE].
static func albedo(role_name: StringName, wear: float, crevice: float) -> Color:
	var pal: Palette = Palette.main()
	var base: Color = pal.color(role_name)
	var c: Color = base.lerp(pal.color(WORN), smoothstep(WEAR_EDGE.x, WEAR_EDGE.y, wear * DEFAULT_WEAR_GAIN))
	return c.lerp(pal.color(CREVICE), clampf(crevice * DEFAULT_CREVICE_GAIN, 0.0, 1.0))
