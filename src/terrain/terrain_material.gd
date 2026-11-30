class_name TerrainMaterial
extends ShaderMaterial
## The sea floor's material (#1173): `terrain.gdshader` blends five layers per pixel from the tile meshes' weights
## ([TerrainLayerWeights]). Colours come from the palette by swatch name ([constant SWATCHES]); detail and normal
## textures from `res://assets/terrain/` (greyscale, never colour). The biome tint is a neutral parameter.

const SHADER: Shader = preload("res://src/terrain/terrain.gdshader")
const TEXTURE_DIR: String = "res://assets/terrain/"
## Layer file stems, in [TerrainLayerWeights] order.
const LAYERS: Array[String] = ["mud", "sand", "gravel", "rock", "cliff"]
const TEXTURE_STEMS: Array[String] = ["mud", "sand", "gravel", "rock", "cliff_rock"]
## Swatch of each layer, in [TerrainLayerWeights] order.
const SWATCHES: Array[StringName] = [&"floor_mud", &"floor_sand", &"floor_gravel", &"floor_rock", &"floor_cliff_rock"]

## Multiplies the whole floor; white is neutral.
@export var biome_tint: Color = Color.WHITE:
	set(v):
		biome_tint = v
		set_shader_parameter(&"biome_tint", Vector3(v.r, v.g, v.b))
@export_range(0.0, 1.0) var roughness: float = 0.95:
	set(v):
		roughness = v
		set_shader_parameter(&"roughness", v)


func _init() -> void:
	shader = SHADER
	var pal: Palette = Palette.main()
	if pal != null and not pal.changed.is_connected(apply):
		pal.changed.connect(apply)
	for i: int in LAYERS.size():
		set_shader_parameter(StringName("detail_" + LAYERS[i]), load("%s%s_detail.png" % [TEXTURE_DIR, TEXTURE_STEMS[i]]))
		set_shader_parameter(StringName("normal_" + LAYERS[i]), load("%s%s_normal.png" % [TEXTURE_DIR, TEXTURE_STEMS[i]]))
	set_shader_parameter(&"macro_variation", load(TEXTURE_DIR + "macro_variation.png"))
	apply()


## Re-reads the palette. Called on creation and whenever the palette changes.
func apply() -> void:
	var pal: Palette = Palette.main()
	if pal == null:
		return
	for i: int in LAYERS.size():
		var c: Color = pal.color(SWATCHES[i])
		set_shader_parameter(StringName("tint_" + LAYERS[i]), Vector3(c.r, c.g, c.b))
	set_shader_parameter(&"biome_tint", Vector3(biome_tint.r, biome_tint.g, biome_tint.b))
	set_shader_parameter(&"roughness", roughness)


## The material a [TerrainSite] puts on its tiles.
static func make(roughness_value: float = 0.95) -> TerrainMaterial:
	var m: TerrainMaterial = TerrainMaterial.new()
	m.roughness = roughness_value
	return m
