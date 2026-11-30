extends TestCase
## The optional surface on a world role material (M28.2).

const PARAMS: Array[StringName] = [&"use_surface", &"surface_detail", &"surface_normal", &"surface_roughness",
	&"surface_tiling", &"detail_strength", &"normal_strength", &"roughness_strength"]


func test_role_without_surface_sets_no_surface_parameters() -> void:
	var m: WorldRoleMaterial = WorldRoleMaterial.make(&"env_deep", 0.5)
	for n: StringName in PARAMS:
		expect(m.get_shader_parameter(n) == null, "no %s without a surface" % n)
	expect(m.get_shader_parameter(&"roughness") == 0.5, "base parameters unchanged")


func test_role_with_surface_sets_textures_tiling_and_strengths() -> void:
	var s: RoleSurface = TestSurface.make()
	s.tiling = 0.25
	s.detail_strength = 0.5
	s.normal_strength = 1.5
	s.roughness_strength = 0.75
	var m: WorldRoleMaterial = WorldRoleMaterial.make(&"env_deep")
	m.surface = s
	expect(m.get_shader_parameter(&"use_surface") == true, "surface on")
	expect(m.get_shader_parameter(&"surface_detail") == s.detail, "detail texture")
	expect(m.get_shader_parameter(&"surface_normal") == s.normal, "normal texture")
	expect(m.get_shader_parameter(&"surface_roughness") == s.roughness, "roughness texture")
	expect(is_equal_approx(float(m.get_shader_parameter(&"surface_tiling")), 0.25), "tiling")
	expect(is_equal_approx(float(m.get_shader_parameter(&"detail_strength")), 0.5), "detail strength")
	expect(is_equal_approx(float(m.get_shader_parameter(&"normal_strength")), 1.5), "normal strength")
	expect(is_equal_approx(float(m.get_shader_parameter(&"roughness_strength")), 0.75), "roughness strength")
	m.surface = null
	expect(m.get_shader_parameter(&"use_surface") == null, "clearing the surface clears the parameters")


func test_surface_edit_reaches_the_material() -> void:
	var s: RoleSurface = TestSurface.make()
	var m: WorldRoleMaterial = WorldRoleMaterial.make(&"env_deep")
	m.surface = s
	s.tiling = 2.0
	s.emit_changed()
	expect(is_equal_approx(float(m.get_shader_parameter(&"surface_tiling")), 2.0), "tiling follows the surface")


func test_generator_is_deterministic_and_shaped() -> void:
	expect(TestSurface.detail_image().get_data() == TestSurface.detail_image().get_data(), "detail deterministic")
	expect(TestSurface.normal_image().get_data() == TestSurface.normal_image().get_data(), "normal deterministic")
	expect(TestSurface.mask_image().get_data() == TestSurface.mask_image().get_data(), "mask deterministic")
	var d: Image = TestSurface.detail_image()
	expect(d.get_pixel(0, 5).r < d.get_pixel(5, 5).r, "grid line darker than cell")
	var mk: Image = TestSurface.mask_image()
	expect(mk.get_pixel(8, 8).r == 1.0 and mk.get_pixel(0, 0).r == 0.0, "dot mask has dots and gaps")
	var n: Color = TestSurface.normal_image().get_pixel(3, 3)
	expect(n.b > 0.5, "normals point out of the surface")
	var s: RoleSurface = TestSurface.make()
	expect(s.detail != null and s.normal != null and s.roughness != null and s.mask != null, "all textures made")
