extends TestCase
## The pattern swatch and mask modes of a world role material (M28.3).

const PARAMS: Array[StringName] = [&"use_pattern", &"pattern_albedo", &"pattern_mode", &"surface_mask",
	&"pattern_contrast", &"pattern_threshold", &"pattern_axis", &"pattern_offset", &"pattern_softness"]


func _material(mode: WorldRoleMaterial.MaskMode) -> WorldRoleMaterial:
	var m: WorldRoleMaterial = WorldRoleMaterial.make(&"env_deep")
	m.surface = TestSurface.make()
	m.pattern = &"env_teal"
	m.mask_mode = mode
	return m


func test_role_without_pattern_sets_no_pattern_parameters() -> void:
	var m: WorldRoleMaterial = WorldRoleMaterial.make(&"env_deep", 0.5)
	m.surface = TestSurface.make()
	for n: StringName in PARAMS:
		expect(m.get_shader_parameter(n) == null, "no %s without a pattern" % n)
	expect(m.get_shader_parameter(&"roughness") == 0.5, "base parameters unchanged")


func test_texture_mode_maps_parameters() -> void:
	var m: WorldRoleMaterial = _material(WorldRoleMaterial.MaskMode.TEXTURE)
	m.pattern_contrast = 4.0
	m.pattern_threshold = 0.3
	expect(m.get_shader_parameter(&"use_pattern") == true, "pattern on")
	expect(int(m.get_shader_parameter(&"pattern_mode")) == 0, "texture mode")
	expect(m.get_shader_parameter(&"surface_mask") == m.surface.mask, "mask texture")
	expect(is_equal_approx(float(m.get_shader_parameter(&"pattern_contrast")), 4.0), "contrast")
	expect(is_equal_approx(float(m.get_shader_parameter(&"pattern_threshold")), 0.3), "threshold")


func test_gradient_mode_needs_no_surface() -> void:
	var m: WorldRoleMaterial = WorldRoleMaterial.make(&"env_deep")
	m.pattern = &"env_teal"
	m.mask_mode = WorldRoleMaterial.MaskMode.GRADIENT
	m.gradient_axis = Vector3(0, 0, 1)
	m.gradient_offset = 0.2
	m.gradient_softness = 0.05
	expect(m.get_shader_parameter(&"use_pattern") == true, "pattern on")
	expect(int(m.get_shader_parameter(&"pattern_mode")) == 1, "gradient mode")
	expect(m.get_shader_parameter(&"pattern_axis") == Vector3(0, 0, 1), "axis")
	expect(is_equal_approx(float(m.get_shader_parameter(&"pattern_offset")), 0.2), "offset")
	expect(is_equal_approx(float(m.get_shader_parameter(&"pattern_softness")), 0.05), "softness")


func test_product_mode_maps_parameters() -> void:
	var m: WorldRoleMaterial = _material(WorldRoleMaterial.MaskMode.PRODUCT)
	expect(int(m.get_shader_parameter(&"pattern_mode")) == 2, "product mode")
	expect(m.get_shader_parameter(&"surface_mask") == m.surface.mask, "mask texture")


func test_texture_mode_without_mask_is_off() -> void:
	var m: WorldRoleMaterial = WorldRoleMaterial.make(&"env_deep")
	m.pattern = &"env_teal"
	expect(m.get_shader_parameter(&"use_pattern") == null, "no surface, no pattern")


func test_swatch_change_reaches_pattern_colour() -> void:
	var pal: Palette = Palette.main()
	var m: WorldRoleMaterial = _material(WorldRoleMaterial.MaskMode.GRADIENT)
	var before: Color = m.get_shader_parameter(&"pattern_albedo")
	expect(before.is_equal_approx(pal.color(&"env_teal")), "pattern colour is the swatch")
	var saved: Color = pal.color(&"env_teal")
	pal.set_color(&"env_teal", Color(0.9, 0.1, 0.2))
	var after: Color = m.get_shader_parameter(&"pattern_albedo")
	pal.set_color(&"env_teal", saved)
	expect(after.is_equal_approx(Color(0.9, 0.1, 0.2)), "swatch edit reaches the pattern")
