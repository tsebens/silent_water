extends TestCase
## The shared wear shader and its parent looks (assets/materials/): each look is a ShaderMaterial on wear_blend.gdshader,
## the noise breakup is on by default, and the colours are palette swatches.

const SHADER_PATH: String = "res://assets/materials/shaders/wear_blend.gdshader"
const LOOKS: Dictionary[String, StringName] = {
	"painted_steel": &"sub_grey",
	"orange_paint": &"sub_orange",
	"dark_paint": &"sub_grey_dark",
}
const WORN_SWATCH: StringName = &"infra_metal"


func _param(m: ShaderMaterial, name: StringName) -> Variant:
	var v: Variant = m.get_shader_parameter(name)
	if v == null:
		v = RenderingServer.shader_get_parameter_default(m.shader.get_rid(), name)
	return v


func test_shader_is_at_the_shared_path_only() -> void:
	expect(ResourceLoader.exists(SHADER_PATH), "shader at the new path")
	expect(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://assets/lookdev")), "no assets/lookdev directory")


func test_each_look_is_a_wear_blend_shader_material() -> void:
	for look: String in LOOKS:
		var m: ShaderMaterial = load("res://assets/materials/looks/%s.tres" % look) as ShaderMaterial
		expect(m != null, "%s loads as a ShaderMaterial" % look)
		if m == null:
			continue
		expect_eq(m.shader.resource_path, SHADER_PATH, "%s uses wear_blend.gdshader" % look)
		expect(float(_param(m, &"breakup_strength")) > 0.0, "%s: breakup is on by default" % look)
		expect(m.shader.get_shader_uniform_list().any(func(u: Dictionary) -> bool: return u["name"] == "show_mask"), "show_mask is a parameter")


func test_look_colours_are_palette_swatches() -> void:
	var palette: Palette = Palette.main()
	for look: String in LOOKS:
		var m: ShaderMaterial = load("res://assets/materials/looks/%s.tres" % look) as ShaderMaterial
		var base: Color = m.get_shader_parameter(&"base_color")
		var worn: Color = m.get_shader_parameter(&"worn_color")
		expect(base.is_equal_approx(palette.color(LOOKS[look])), "%s base_color is %s" % [look, LOOKS[look]])
		expect(worn.is_equal_approx(palette.color(WORN_SWATCH)), "%s worn_color is %s" % [look, WORN_SWATCH])
