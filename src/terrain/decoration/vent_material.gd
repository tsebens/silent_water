class_name VentMaterial
extends ShaderMaterial
## The hydrothermal vent surface (#1305): `vent.gdshader` draws dark mineral rock with rust, ochre and pale yellow
## sulphide staining near the top, the rock layer's detail projected in world space, the world's sun-path absorption and
## no emission. Colours come from the palette by swatch name ([constant SWATCHES]); detail textures are the terrain's
## greyscale rock layer. The staining's height range is per instance ([method set_range], done by [VentScene]).

const SHADER: Shader = preload("res://src/terrain/decoration/vent.gdshader")
const DETAIL: Texture2D = preload("res://assets/palette/textures/rock/rock_detail.png")
const NORMAL: Texture2D = preload("res://assets/palette/textures/rock/rock_normal.png")
## Shader uniform to palette swatch.
const SWATCHES: Dictionary = {
	&"tint_rock": &"floor_rock_black",
	&"tint_base": &"floor_rock",
	&"tint_rust": &"vent_rust",
	&"tint_ochre": &"vent_ochre",
	&"tint_sulphide": &"vent_sulphide",
}

static var _shared: VentMaterial = null


func _init() -> void:
	shader = SHADER
	var pal: Palette = Palette.main()
	if pal != null and not pal.changed.is_connected(apply):
		pal.changed.connect(apply)
	set_shader_parameter(&"detail_tex", DETAIL)
	set_shader_parameter(&"normal_tex", NORMAL)
	apply()


## Re-reads the palette. Called on creation and whenever the palette changes.
func apply() -> void:
	var pal: Palette = Palette.main()
	if pal == null:
		return
	for uniform: StringName in SWATCHES:
		var c: Color = pal.color(SWATCHES[uniform] as StringName)
		set_shader_parameter(uniform, Color(c.r, c.g, c.b))


## The one material every vent shares.
static func shared() -> VentMaterial:
	if _shared == null:
		_shared = VentMaterial.new()
	return _shared


## Tells a mesh where the foot and top of its shape are (local metres), so the staining sits near the top.
static func set_range(mesh: GeometryInstance3D, foot_y: float, top_y: float) -> void:
	mesh.set_instance_shader_parameter(&"foot_y", foot_y)
	mesh.set_instance_shader_parameter(&"top_y", top_y)
