extends TestCase
## The shared wear shader and its parent looks (assets/palette/): each look is a ShaderMaterial on wear_blend.gdshader,
## the noise breakup is on by default, the paint colours are palette swatches and worn areas are the shared worn metal.

const SHADER_PATH: String = "res://assets/palette/shaders/wear_blend.gdshader"
const LOOKS: Dictionary[String, StringName] = {
	"painted_steel": &"sub_grey",
	"orange_paint": &"sub_orange",
	"dark_paint": &"sub_grey_dark",
}
const WORN_SURFACE: String = "polished_steel"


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
		var m: ShaderMaterial = load("res://assets/palette/looks/%s.tres" % look) as ShaderMaterial
		expect(m != null, "%s loads as a ShaderMaterial" % look)
		if m == null:
			continue
		expect_eq(m.shader.resource_path, SHADER_PATH, "%s uses wear_blend.gdshader" % look)
		expect(float(_param(m, &"breakup_strength")) > 0.0, "%s: breakup is on by default" % look)
		expect(m.shader.get_shader_uniform_list().any(func(u: Dictionary) -> bool: return u["name"] == "show_mask"), "show_mask is a parameter")


func test_look_colours_are_palette_swatches() -> void:
	var palette: Palette = Palette.main()
	for look: String in LOOKS:
		var m: ShaderMaterial = load("res://assets/palette/looks/%s.tres" % look) as ShaderMaterial
		var base: Color = m.get_shader_parameter(&"base_color")
		expect(base.is_equal_approx(palette.color(LOOKS[look])), "%s base_color is %s" % [look, LOOKS[look]])
		# Worn areas are the shared worn metal (#2388): the library surface the sub's coats wear to, in the shader's own tone.
		expect(m.get_shader_parameter(&"worn_color") == null, "%s leaves worn_color to the shader, as the coat looks do" % look)
		var worn: Texture2D = m.get_shader_parameter(&"worn_albedo") as Texture2D
		expect(worn != null and worn.resource_path.contains(WORN_SURFACE), "%s wears to %s" % [look, WORN_SURFACE])
