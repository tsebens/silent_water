extends TestCase
## Marine snow: depth-dependent density wiring.


func test_peak_depth_is_the_light_gone_depth() -> void:
	# The depth where the absorption curve reaches zero in every channel.
	var gone: float = WaterLight.LIGHT_GONE_DEPTH_M
	expect_near(OceanSurface.SNOW_PEAK_DEPTH, gone)
	expect_near(gone, 200.0)
	expect(WaterLight.absorb(gone) == Vector3.ZERO, "no light left at the peak depth")
	expect(WaterLight.absorb(gone - 1.0).z > 0.0, "some blue light just above it")
	expect(not is_equal_approx(OceanSurface.SNOW_PEAK_DEPTH, 40.0), "no longer the old 40 m ramp")


func test_flakes_do_not_glow() -> void:
	var code: String = (preload("res://src/world/marine_snow.gdshader") as Shader).code
	expect(not code.contains("self_glow"), "no self_glow in the snow shader")
	expect(not code.contains("EMISSION"), "snow emits nothing")
	expect(not code.contains("unshaded"), "snow is not unshaded")
	expect(not code.contains("BACKLIGHT"), "no constant transmitted light that shows flakes in the dark")
	expect(not code.contains("AMBIENT"), "no ambient lift")
	expect(not code.contains("DIFFUSE_LIGHT") and not code.contains("SPECULAR_LIGHT"), "no light override")


func test_transparents_include_the_water_model_and_set_its_uniforms() -> void:
	var shaders: Dictionary = {
		"marine snow": preload("res://src/world/marine_snow.gdshader"),
		"ocean surface": preload("res://src/world/ocean_surface.gdshader"),
		"dome glass": preload("res://src/sub/dome_glass.gdshader"),
	}
	for label: String in shaders:
		var code: String = (shaders[label] as Shader).code
		expect(code.contains('#include "res://src/world/water_light.gdshaderinc"'), "%s includes water_light" % label)
		expect(code.contains("view_transmit("), "%s attenuates over the view path" % label)
	var inc: String = FileAccess.get_file_as_string("res://src/world/water_light.gdshaderinc")
	for name: StringName in [WorldRoleMaterial.DEPTH_ROW, SurfaceLighting.WATERLINE_GLOBAL, SurfaceLighting.SCATTER_BASE]:
		expect(inc.contains("global uniform") and inc.contains(String(name)), "include declares %s" % name)
		expect(ProjectSettings.has_setting("shader_globals/%s" % name), "project declares global %s" % name)
	var snow: MarineSnow = MarineSnow.new()
	runner.add_child(snow)
	var sm: ShaderMaterial = snow.material_override as ShaderMaterial
	snow.free()
	var surface: OceanSurface = OceanSurface.new()
	runner.add_child(surface)
	var om: ShaderMaterial = surface.material_override as ShaderMaterial
	expect(om.get_shader_parameter(&"hull_size") == SubLayout.hull_size(), "surface hull set")
	surface.free()
	var model: SubModel = SubModel.new()
	var glass: ShaderMaterial = model._material_for(SubModel.GLASS_PART) as ShaderMaterial
	expect(glass != null and glass.shader == SubModel.DOME_GLASS, "dome glass uses its shader")
	expect(glass.get_shader_parameter(&"hull_half_extents") == SubController.HULL_SIZE * 0.5, "glass hull set")
	model.free()


func test_surface_underside_is_unabsorbed_at_zone_zero() -> void:
	expect(WaterLight.absorb(0.0) == Vector3.ONE, "full light at the surface")


func test_ready_sets_shader_uniforms() -> void:
	var snow: MarineSnow = MarineSnow.new()
	runner.add_child(snow)
	var m: ShaderMaterial = snow.material_override as ShaderMaterial
	expect_near(float(m.get_shader_parameter(&"peak_depth")), WaterLight.LIGHT_GONE_DEPTH_M)
	expect_near(float(m.get_shader_parameter(&"surface_y")), OceanSurface.SURFACE_Y)
	expect_near(float(m.get_shader_parameter(&"curve_power")), OceanSurface.SNOW_CURVE_POWER)
	expect_near(float(m.get_shader_parameter(&"density_scale")), OceanSurface.SNOW_DENSITY_SCALE)
	expect_near(OceanSurface.SNOW_DENSITY_SCALE, 2.0 / 3.0)
	var code: String = (preload("res://src/world/marine_snow.gdshader") as Shader).code
	expect(code.contains("density_scale * pow("), "shader applies the density scale")
	snow.free()


func test_flakes_have_stable_thresholds() -> void:
	var snow: MarineSnow = MarineSnow.new()
	snow.flake_count = 10
	var arrays: Array = snow._build_mesh().surface_get_arrays(0)
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	expect(colors.size() == 40, "four vertices per flake")
	for i: int in range(10):
		for c: int in range(1, 4):
			expect_near(colors[i * 4 + c].r, colors[i * 4].r)
	snow.free()
