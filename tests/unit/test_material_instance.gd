extends TestCase
## MaterialInstance (docs/palette.md): inherits a parent's shader and parameters, overrides win, changes
## propagate down the chain, cycles are refused, and a save holds only the overrides.

const SAVE_PATH: String = "user://test_material_instance.tres"


func _shader() -> Shader:
	var s: Shader = Shader.new()
	s.code = "shader_type spatial;\nuniform vec4 tint : source_color = vec4(1.0);\nuniform float amount = 0.5;\nuniform float other = 2.0;\nvoid fragment() { ALBEDO = tint.rgb * amount * other; }\n"
	return s


func _look() -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = _shader()
	m.set_shader_parameter(&"amount", 0.25)
	m.set_shader_parameter(&"other", 3.0)
	return m


func _instance(parent: ShaderMaterial) -> MaterialInstance:
	var mi: MaterialInstance = MaterialInstance.new()
	mi.parent = parent
	return mi


func test_inherits_shader_and_parameters() -> void:
	var look: ShaderMaterial = _look()
	var mi: MaterialInstance = _instance(look)
	expect(mi.get_parent_shader() == look.shader, "shader is the parent's")
	expect_eq(mi.get_parameter(&"amount"), 0.25)
	expect_eq(mi.get_parameter(&"other"), 3.0)


func test_override_wins() -> void:
	var look: ShaderMaterial = _look()
	var mi: MaterialInstance = _instance(look)
	mi.overrides = {&"amount": 0.9}
	expect_eq(mi.get_parameter(&"amount"), 0.9)
	expect_eq(mi.get_parameter(&"other"), 3.0, "others still inherited")


func test_inspector_edit_records_override() -> void:
	var mi: MaterialInstance = _instance(_look())
	mi.set("shader_parameter/amount", 0.8)
	expect(mi.is_overridden(&"amount"))
	expect_eq(mi.get_parameter(&"amount"), 0.8)
	mi.set("shader_parameter/amount", 0.25)
	expect(not mi.is_overridden(&"amount"), "setting the inherited value clears the override")


func test_parent_change_propagates_through_two_levels() -> void:
	var look: ShaderMaterial = _look()
	var mid: MaterialInstance = _instance(look)
	var leaf: MaterialInstance = _instance(mid)
	mid.overrides = {&"other": 7.0}
	expect_eq(leaf.get_parameter(&"other"), 7.0)
	look.set_shader_parameter(&"amount", 0.75)
	look.emit_changed()
	expect_eq(mid.get_parameter(&"amount"), 0.75)
	expect_eq(leaf.get_parameter(&"amount"), 0.75, "two levels down")
	leaf.overrides = {&"amount": 0.1}
	look.set_shader_parameter(&"amount", 0.6)
	look.emit_changed()
	expect_eq(leaf.get_parameter(&"amount"), 0.1, "override survives a parent change")


func test_clear_override_reverts() -> void:
	var mi: MaterialInstance = _instance(_look())
	mi.overrides = {&"amount": 0.9}
	mi.clear_override(&"amount")
	expect(not mi.is_overridden(&"amount"))
	expect_eq(mi.get_parameter(&"amount"), 0.25)


func test_cycle_is_refused() -> void:
	var a: MaterialInstance = _instance(_look())
	var b: MaterialInstance = _instance(a)
	a.parent = b
	expect(a.parent != b, "a loop is refused")
	a.parent = a
	expect(a.parent != a, "self parent is refused")


func test_save_keeps_only_overrides() -> void:
	var look: ShaderMaterial = _look()
	var path: String = "user://test_material_instance_look.tres"
	expect_eq(ResourceSaver.save(look, path), OK)
	var saved_look: ShaderMaterial = load(path) as ShaderMaterial
	var mi: MaterialInstance = _instance(saved_look)
	mi.overrides = {&"amount": 0.9}
	expect_eq(ResourceSaver.save(mi, SAVE_PATH), OK)
	var text: String = FileAccess.get_file_as_string(SAVE_PATH)
	expect(text.contains("shader_parameter/amount"), "override is stored")
	expect(not text.contains("shader_parameter/other"), "inherited parameter is not stored")
	expect(not text.contains("shader_parameter/tint"), "unset parameter is not stored")
	expect(not text.contains("shader = "), "the shader is not copied")
	var back: MaterialInstance = ResourceLoader.load(SAVE_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as MaterialInstance
	expect(back != null)
	expect_eq(back.overrides.size(), 1)
	expect_eq(back.get_parameter(&"amount"), 0.9)
	expect_eq(back.get_parameter(&"other"), 3.0, "inherited again after reload")
	DirAccess.remove_absolute(SAVE_PATH)
	DirAccess.remove_absolute(path)
