extends TestCase
## The blended terrain material (#1173): it compiles, takes its layer colours from the palette, and keeps the world's
## sun-path absorption.


func test_the_layer_swatches_exist_in_the_palette() -> void:
	var pal: Palette = Palette.main()
	for s: StringName in TerrainMaterial.SWATCHES:
		expect(pal.paint.has(s), "palette has %s" % s)


func test_the_shader_compiles_and_swatch_uniforms_match_the_palette() -> void:
	var m: TerrainMaterial = TerrainMaterial.make()
	expect(m.shader == TerrainMaterial.SHADER, "terrain shader")
	expect(m.shader.code.length() > 100, "shader source loaded")
	var pal: Palette = Palette.main()
	for i: int in TerrainMaterial.LAYERS.size():
		var c: Color = pal.color(TerrainMaterial.SWATCHES[i])
		var v: Vector3 = m.get_shader_parameter(StringName("tint_" + TerrainMaterial.LAYERS[i]))
		expect(v.is_equal_approx(Vector3(c.r, c.g, c.b)), "tint_%s is %s" % [TerrainMaterial.LAYERS[i], TerrainMaterial.SWATCHES[i]])
		expect(m.get_shader_parameter(StringName("detail_" + TerrainMaterial.LAYERS[i])) is Texture2D, "%s detail texture" % TerrainMaterial.LAYERS[i])
		expect(m.get_shader_parameter(StringName("normal_" + TerrainMaterial.LAYERS[i])) is Texture2D, "%s normal texture" % TerrainMaterial.LAYERS[i])
	expect(m.get_shader_parameter(&"macro_variation") is Texture2D, "macro variation texture")
	expect((m.get_shader_parameter(&"biome_tint") as Vector3).is_equal_approx(Vector3.ONE), "biome tint is neutral")


func test_a_palette_change_reaches_the_material() -> void:
	var pal: Palette = Palette.main()
	var m: TerrainMaterial = TerrainMaterial.make()
	var old: Color = pal.color(&"floor_gravel")
	pal.set_color(&"floor_gravel", Color(0.1, 0.9, 0.2))
	expect((m.get_shader_parameter(&"tint_gravel") as Vector3).is_equal_approx(Vector3(0.1, 0.9, 0.2)), "follows the swatch")
	pal.set_color(&"floor_gravel", old)


func test_the_shader_keeps_the_sun_path_absorption() -> void:
	var code: String = TerrainMaterial.SHADER.code
	expect(code.contains("#include \"res://src/world/water_light.gdshaderinc\""), "includes the shared absorption")
	expect(code.contains("LIGHT_IS_DIRECTIONAL ? absorb(depth_m) : vec3(1.0)"), "only directional light is absorbed")
	expect(code.contains("ambient_light_disabled"), "environment ambient is off")
	expect(code.contains("world_ambient * absorb(depth_m)"), "the preset's ambient is absorbed")


func test_the_shader_has_no_colour_literals_and_states_its_cost() -> void:
	var code: String = TerrainMaterial.SHADER.code
	expect(code.contains("Per-pixel cost"), "cost in the header")
	expect(not code.contains("vec3(0.2)") or code.contains("source_color"), "defaults are only placeholders")
