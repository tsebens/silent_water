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
	var arr: TextureLayered = m.get_shader_parameter(&"layers") as TextureLayered
	expect(arr != null, "the layers' texture array is bound")
	if arr != null:
		expect_eq(arr.get_layers(), TerrainMaterial.LAYERS.size(), "a slice per layer")
		expect(arr.has_mipmaps(), "the array has mipmaps")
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


func test_steep_and_detail_distance_parameters_exist_with_documented_defaults() -> void:
	var m: TerrainMaterial = TerrainMaterial.make()
	var uniforms: Dictionary = {}
	for u: Dictionary in m.shader.get_shader_uniform_list():
		uniforms[StringName(u["name"])] = true
	for n: StringName in [&"steep_threshold", &"steep_blend", &"detail_distance_m", &"detail_fade_m", &"macro_large_m", &"macro_strength"]:
		expect(uniforms.has(n), "shader has %s (so it compiles)" % n)
	expect_eq(m.get_shader_parameter(&"steep_threshold"), TerrainMaterial.DEFAULT_STEEP_THRESHOLD)
	expect_eq(m.get_shader_parameter(&"detail_distance_m"), TerrainMaterial.DEFAULT_DETAIL_DISTANCE_M)
	var code: String = TerrainMaterial.SHADER.code
	expect(code.contains("uniform float steep_threshold : hint_range(0.0, 1.0) = %.2f;" % TerrainMaterial.DEFAULT_STEEP_THRESHOLD), "shader default matches the constant")
	expect(code.contains("detail_distance_m = %.1f;" % TerrainMaterial.DEFAULT_DETAIL_DISTANCE_M), "detail distance default matches")
	expect(code.contains("macro_large_m = %.1f;" % TerrainMaterial.DEFAULT_MACRO_LARGE_M), "large macro default matches")


func test_second_scale_and_mid_scale_defaults_match_and_the_ratio_is_not_whole() -> void:
	var code: String = TerrainMaterial.SHADER.code
	expect(code.contains("detail_second_ratio : hint_range(1.5, 8.0) = %.1f;" % TerrainMaterial.DEFAULT_DETAIL_SECOND_RATIO), "ratio default matches")
	expect(code.contains("detail_second_mix : hint_range(0.0, 1.0) = %.1f;" % TerrainMaterial.DEFAULT_DETAIL_SECOND_MIX), "mix default matches")
	expect(code.contains("mid_scale_m : hint_range(10.0, 30.0) = %.1f;" % TerrainMaterial.DEFAULT_MID_SCALE_M), "mid size default matches")
	expect(code.contains("mid_strength : hint_range(0.0, 1.0) = %.2f;" % TerrainMaterial.DEFAULT_MID_STRENGTH), "mid strength default matches")
	expect(not is_equal_approx(TerrainMaterial.DEFAULT_DETAIL_SECOND_RATIO, roundf(TerrainMaterial.DEFAULT_DETAIL_SECOND_RATIO)), "ratio is not whole")
	expect(TerrainMaterial.DEFAULT_MID_SCALE_M >= 10.0 and TerrainMaterial.DEFAULT_MID_SCALE_M <= 30.0, "mid size is 10-30 m")
	expect(code.contains("Final fetch counts"), "header states the final fetch counts")
	var uniforms: Dictionary = {}
	for u: Dictionary in TerrainMaterial.make().shader.get_shader_uniform_list():
		uniforms[StringName(u["name"])] = true
	for n: StringName in [&"detail_second_ratio", &"detail_second_mix", &"mid_scale_m", &"mid_strength"]:
		expect(uniforms.has(n), "shader has %s" % n)


func test_the_steep_parameters_are_settable() -> void:
	var m: TerrainMaterial = TerrainMaterial.make()
	m.steep_threshold = 0.5
	m.detail_distance_m = 30.0
	expect_eq(m.get_shader_parameter(&"steep_threshold"), 0.5)
	expect_eq(m.get_shader_parameter(&"detail_distance_m"), 30.0)


func test_the_header_states_triplanar_only_on_steep_fragments() -> void:
	var code: String = TerrainMaterial.SHADER.code
	expect(code.contains("triplanar only on steep fragments"), "cost note")
	expect(code.contains("Beyond the detail distance"), "far fallback documented")


func test_the_terrain_review_sheets_are_committed() -> void:
	for kind: String in TerrainShot.KINDS:
		for v: String in ["before", "after"]:
			var path: String = "res://docs/shots/1175/%s_%s.png" % [kind, v]
			expect(FileAccess.file_exists(path), "%s exists" % path)


func test_the_terrain_shot_arguments() -> void:
	var a: Dictionary = TerrainShot.parse_args(PackedStringArray(["terrain_cliff", "--out", "x.png", "--before", "o.gdshader"]))
	expect_eq(a["errors"].size(), 0)
	expect_eq(a["kind"], "cliff")
	expect(TerrainShot.parse_args(PackedStringArray(["terrain_moon"]))["errors"].size() > 0, "unknown kind")
	expect(TerrainShot.parse_args(PackedStringArray([]))["errors"].size() > 0, "kind required")


func test_stochastic_tiling_is_deterministic_and_on_by_default() -> void:
	var m: TerrainMaterial = TerrainMaterial.make()
	var code: String = TerrainMaterial.SHADER.code
	var body: String = code.substr(code.find("render_mode"))
	for banned: String in ["TIME", "rand(", "random"]:
		expect(not body.contains(banned), "shader code has no %s" % banned)
	var uniforms: Dictionary = {}
	for u: Dictionary in m.shader.get_shader_uniform_list():
		uniforms[StringName(u["name"])] = true
	for n: StringName in [&"stochastic_tiling", &"tiling_variants", &"tiling_rotation", &"tiling_rotation_sand"]:
		expect(uniforms.has(n), "shader has %s" % n)
	expect(code.contains("uniform bool stochastic_tiling = true;"), "tiling defaults on in the shader")
	expect(code.contains("tiling_variants : hint_range(1.0, 32.0) = %.1f;" % TerrainMaterial.DEFAULT_TILING_VARIANTS), "variants default matches")
	expect(code.contains("tiling_rotation : hint_range(0.0, 1.0) = %.1f;" % TerrainMaterial.DEFAULT_TILING_ROTATION), "rotation default matches")
	expect_eq(m.stochastic_tiling, TerrainMaterial.DEFAULT_STOCHASTIC_TILING)
	expect(m.get_shader_parameter(&"stochastic_tiling") == true, "default is on")
	m.stochastic_tiling = false
	expect(m.get_shader_parameter(&"stochastic_tiling") == false, "can be switched off")


func test_the_header_states_the_tiling_fetch_counts() -> void:
	var code: String = TerrainMaterial.SHADER.code
	expect(code.contains("at most 12 at a"), "flat count")
	expect(code.contains("at worst 27"), "worst-case count")


func test_the_terrain_shot_height_tiling_and_bench_arguments() -> void:
	var a: Dictionary = TerrainShot.parse_args(PackedStringArray(["terrain_mud", "--height", "20", "--tiling", "off", "--bench", "30"]))
	expect_eq(a["errors"].size(), 0)
	expect_eq(a["height"], 20.0)
	expect_eq(a["tiling"], false)
	expect_eq(a["bench"], 30)
	var d: Dictionary = TerrainShot.parse_args(PackedStringArray(["terrain_mud"]))
	expect_eq(d["tiling"], true)
	expect_eq(d["height"], 0.0)
	expect(TerrainShot.parse_args(PackedStringArray(["terrain_mud", "--tiling", "maybe"]))["errors"].size() > 0, "bad tiling")
	expect(TerrainShot.parse_args(PackedStringArray(["terrain_mud", "--height", "-3"]))["errors"].size() > 0, "bad height")


func test_each_layer_has_its_own_roughness() -> void:
	var m: TerrainMaterial = TerrainMaterial.make()
	var code: String = TerrainMaterial.SHADER.code
	for i: int in TerrainMaterial.LAYERS.size():
		var layer: String = TerrainMaterial.LAYERS[i]
		expect_near(float(m.get_shader_parameter(StringName("rough_" + layer))), TerrainMaterial.DEFAULT_LAYER_ROUGHNESS[i], 0.0001, "rough_%s default" % layer)
		expect(code.contains("uniform float rough_%s : hint_range(0.0, 1.0) = %.2f;" % [layer, TerrainMaterial.DEFAULT_LAYER_ROUGHNESS[i]]), "shader default for %s matches the constant" % layer)
	expect(TerrainMaterial.DEFAULT_LAYER_ROUGHNESS[TerrainLayerWeights.MUD] < TerrainMaterial.DEFAULT_LAYER_ROUGHNESS[TerrainLayerWeights.SAND], "silt is smoother than sand")
	expect_eq(TerrainMaterial.ROUGHNESS_TEXTURED.size(), 3, "mud, sand and gravel have roughness textures")
	expect_eq(m.get_shader_parameter(&"roughness_scale"), 1.0)
	expect(not code.contains("uniform float roughness :"), "the single roughness value is gone")


func test_layer_roughness_and_scale_are_settable() -> void:
	var m: TerrainMaterial = TerrainMaterial.make(0.8)
	expect_near(float(m.get_shader_parameter(&"roughness_scale")), 0.8, 0.0001, "make() sets the scale")
	m.layer_roughness = PackedFloat32Array([0.5, 0.6, 0.7, 0.8, 0.9])
	expect_near(float(m.get_shader_parameter(&"rough_mud")), 0.5, 0.0001, "mud follows")
	expect_near(float(m.get_shader_parameter(&"rough_cliff")), 0.9, 0.0001, "cliff follows")
	m.apply()
	expect_near(float(m.get_shader_parameter(&"rough_gravel")), 0.7, 0.0001, "a palette re-apply keeps the layer values")


func test_the_shader_reads_one_texture_array_and_blends_the_heaviest_layers() -> void:
	var m: TerrainMaterial = TerrainMaterial.make()
	var uniforms: Dictionary = {}
	for u: Dictionary in m.shader.get_shader_uniform_list():
		uniforms[StringName(u["name"])] = true
	expect(uniforms.has(&"layers"), "one texture array")
	expect(uniforms.has(&"layer_count"), "layer count is a parameter")
	for layer: String in TerrainMaterial.LAYERS:
		for kind: String in ["detail_", "normal_", "roughness_"]:
			expect(not uniforms.has(StringName(kind + layer)), "no %s%s sampler" % [kind, layer])
	var code: String = TerrainMaterial.SHADER.code
	expect_eq(code.count("uniform sampler2D "), 1, "the macro variation is the only 2D sampler")
	expect(code.contains("uniform int layer_count : hint_range(2, 3) = %d;" % TerrainMaterial.DEFAULT_LAYER_COUNT), "layer count default matches")
	expect_eq(int(m.get_shader_parameter(&"layer_count")), 3)
	m.layer_count = 2
	expect_eq(int(m.get_shader_parameter(&"layer_count")), 2, "settable")


func test_an_exact_tie_of_the_kept_and_dropped_layers_keeps_a_weight() -> void:
	# #2370: four layers at 64/255 made the cut equal to every kept weight, so the pixel had none and drew black.
	var code: String = TerrainMaterial.SHADER.code
	expect(code.contains("float cut = min(w[ord[kept]], w[ord[0]] - 0.0001);"), "the cut stays below the heaviest weight")
