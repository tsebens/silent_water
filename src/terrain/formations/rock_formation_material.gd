class_name RockFormationMaterial
extends ShaderMaterial
## The rock formations' surface (M36.4, #2412): `rock_formation.gdshader` over one of the rock swatches, reading the surface
## data RockMesh writes. The swatches are the decoration rocks' ([RockMaterial]): wear toward `floor_rock_light`, crevices
## toward `floor_rock_black`, silt toward `floor_silt`. Colours come from the palette only; the shader's other parameters
## keep their defaults (a look pass tunes them). One material per role is shared ([method for_role]).

const SHADER: Shader = preload("res://src/terrain/formations/rock_formation.gdshader")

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
	set_shader_parameter(&"tint_worn", _rgb(pal.color(RockMaterial.WORN)))
	set_shader_parameter(&"tint_crevice", _rgb(pal.color(RockMaterial.CREVICE)))
	set_shader_parameter(&"tint_silt", _rgb(pal.color(RockMaterial.SILT)))


static func _rgb(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)


## The shared material of [param role_name] (one of [constant RockMaterial.ROLES]), or null if it is not a rock role.
static func for_role(role_name: StringName = &"floor_rock") -> RockFormationMaterial:
	if not RockMaterial.ROLES.has(role_name):
		return null
	if not _shared.has(role_name) or not is_instance_valid(_shared[role_name]):
		_shared[role_name] = RockFormationMaterial.new(role_name)
	return _shared[role_name]
