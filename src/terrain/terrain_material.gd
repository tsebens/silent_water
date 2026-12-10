class_name TerrainMaterial
extends ShaderMaterial
## The sea floor's material (#1173): `terrain.gdshader` blends five layers per pixel from the tile meshes' weights
## ([TerrainLayerWeights]). Colours come from the palette by swatch name ([constant SWATCHES]); the layers' detail,
## roughness and normal maps from one texture array ([constant LAYER_ARRAY], #2332; a slice per layer, never colour), made
## by `tools/terrain_textures/`. The biome tint is a neutral parameter.
## Each layer has its own roughness ([member layer_roughness], #2331); soft layers also have a roughness map.

const SHADER: Shader = preload("res://src/terrain/terrain.gdshader")
const TEXTURE_DIR: String = "res://assets/palette/textures/"
## The layers' texture array (#2332): a slice per layer in [TerrainLayerWeights] order; R detail, G roughness, B/A the
## normal's x and y.
const LAYER_ARRAY: String = TEXTURE_DIR + "terrain_layers/terrain_layers.webp"
## Layer names (the shader's uniform suffixes), in [TerrainLayerWeights] order, and the texture generator's file stems.
const LAYERS: Array[String] = ["mud", "sand", "gravel", "rock", "cliff"]
const TEXTURE_STEMS: Array[String] = ["mud", "sand", "gravel", "rock", "cliff_rock"]
## Swatch of each layer, in [TerrainLayerWeights] order.
const SWATCHES: Array[StringName] = [&"floor_mud", &"floor_sand", &"floor_gravel", &"floor_rock", &"floor_cliff_rock"]

## Each layer's roughness, in [TerrainLayerWeights] order: silt keeps a soft sheen under a lamp, gravel and rock are matte.
const DEFAULT_LAYER_ROUGHNESS: PackedFloat32Array = [0.78, 0.88, 0.84, 0.9, 0.95]
## Layers with a roughness map in their slice (0.5 is neutral: it varies the layer's value; the others are flat 0.5).
const ROUGHNESS_TEXTURED: Array[String] = ["mud", "sand", "gravel"]

## Defaults of the steep-projection, macro and detail-distance parameters (#1175); see terrain.gdshader.
## Surface-normal up component below which side projection takes over from top-down, and the width of the blend.
const DEFAULT_STEEP_THRESHOLD: float = 0.75
const DEFAULT_STEEP_BLEND: float = 0.12
## View distance (m) beyond which detail and normal textures are skipped, and the fade width (m).
const DEFAULT_DETAIL_DISTANCE_M: float = 60.0
const DEFAULT_DETAIL_FADE_M: float = 25.0
## Repeat (m) of the second, larger macro noise, and how strongly it varies the brightness.
const DEFAULT_MACRO_LARGE_M: float = 400.0
const DEFAULT_MACRO_STRENGTH: float = 0.3
## Stochastic tiling of the detail and normal textures (#1701): on by default, the variant span of the macro noise, and
## how much of a full turn the variants rotate.
const DEFAULT_STOCHASTIC_TILING: bool = true
const DEFAULT_TILING_VARIANTS: float = 8.0
const DEFAULT_TILING_ROTATION: float = 1.0
## Second detail scale and mid-scale variation (#1702): the second scale's repeat as a ratio of the first (never whole),
## its weight, and the mid-scale variation's size (m) and strength.
const DEFAULT_DETAIL_SECOND_RATIO: float = 4.3
const DEFAULT_DETAIL_SECOND_MIX: float = 0.5
const DEFAULT_MID_SCALE_M: float = 18.0
const DEFAULT_MID_STRENGTH: float = 0.12
## Layers a pixel blends (#2332): the three heaviest.
const DEFAULT_LAYER_COUNT: int = 3

## Multiplies the whole floor; white is neutral.
@export var biome_tint: Color = Color.WHITE:
	set(v):
		biome_tint = v
		set_shader_parameter(&"biome_tint", Vector3(v.r, v.g, v.b))
## Scales every layer's roughness; 1 is as authored.
@export_range(0.0, 2.0) var roughness_scale: float = 1.0:
	set(v):
		roughness_scale = v
		set_shader_parameter(&"roughness_scale", v)
## Roughness of mud, sand, gravel, rock and cliff rock.
@export var layer_roughness: PackedFloat32Array = DEFAULT_LAYER_ROUGHNESS:
	set(v):
		layer_roughness = v
		_apply_layer_roughness()
## Steepness threshold: ground whose normal's up component is below this is projected from the side.
@export_range(0.0, 1.0) var steep_threshold: float = DEFAULT_STEEP_THRESHOLD:
	set(v):
		steep_threshold = v
		set_shader_parameter(&"steep_threshold", v)
## View distance beyond which the floor is its layer colours only.
@export var detail_distance_m: float = DEFAULT_DETAIL_DISTANCE_M:
	set(v):
		detail_distance_m = v
		set_shader_parameter(&"detail_distance_m", v)
## Stochastic tiling on: each texture read blends two hashed offsets and rotations. Off is a plain read.
@export var stochastic_tiling: bool = DEFAULT_STOCHASTIC_TILING:
	set(v):
		stochastic_tiling = v
		set_shader_parameter(&"stochastic_tiling", v)
## How many of the heaviest layers a pixel reads and blends (#2332): 3 keeps three-way boundaries, 2 is cheaper.
@export_range(2, 3) var layer_count: int = DEFAULT_LAYER_COUNT:
	set(v):
		layer_count = v
		set_shader_parameter(&"layer_count", v)


func _init() -> void:
	shader = SHADER
	var pal: Palette = Palette.main()
	if pal != null and not pal.changed.is_connected(apply):
		pal.changed.connect(apply)
	set_shader_parameter(&"layers", load(LAYER_ARRAY))
	set_shader_parameter(&"macro_variation", load(TEXTURE_DIR + "macro_variation/macro_variation.png"))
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
	set_shader_parameter(&"roughness_scale", roughness_scale)
	_apply_layer_roughness()
	set_shader_parameter(&"steep_threshold", steep_threshold)
	set_shader_parameter(&"detail_distance_m", detail_distance_m)
	set_shader_parameter(&"stochastic_tiling", stochastic_tiling)
	set_shader_parameter(&"layer_count", layer_count)


func _apply_layer_roughness() -> void:
	for i: int in mini(LAYERS.size(), layer_roughness.size()):
		set_shader_parameter(StringName("rough_" + LAYERS[i]), layer_roughness[i])


## The material a [TerrainSite] puts on its tiles.
static func make(roughness_scale_value: float = 1.0) -> TerrainMaterial:
	var m: TerrainMaterial = TerrainMaterial.new()
	m.roughness_scale = roughness_scale_value
	return m
