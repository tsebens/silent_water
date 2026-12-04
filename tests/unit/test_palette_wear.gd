extends TestCase
## Wear in the role shader (docs/palette.md, "Wear"): a baked weight in COLOR_0 where the mesh has one, the role's
## uniform wear where it does not; the wear carries no colour; the shader still reads the swatch alone.

const SHADER_FILE: String = "res://src/palette/shaders/textured_role.gdshader"
const NO_COLOR: Color = Color(1.0, 1.0, 1.0, 1.0)      # what the engine reads for a mesh without COLOR_0


func _mat() -> TexturedRoleMaterial:
	var m: TexturedRoleMaterial = TexturedRoleMaterial.new()
	m.swatch = &"sub_grey"
	m.wear = 0.3
	m.wear_gain = 0.5
	return m


func test_baked_weight_is_used_where_present_and_uniform_wear_where_absent() -> void:
	var m: TexturedRoleMaterial = _mat()
	expect_near(m.wear_at(Color(0.8, 0.0, 0.0, 0.0)), 0.4, 0.0001, "baked 0.8 x gain 0.5")
	expect_near(m.wear_at(Color(0.0, 0.0, 0.0, 0.0)), 0.0, 0.0001, "baked zero stays zero, not the uniform wear")
	expect_near(m.wear_at(NO_COLOR), 0.3, 0.0001, "no COLOR_0: the role's wear")


func test_mesh_with_and_without_color_0() -> void:
	var m: TexturedRoleMaterial = _mat()
	for with_colour: bool in [true, false]:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0)])
		if with_colour:
			arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color(1, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0)])
		var mesh: ArrayMesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var got: Array = mesh.surface_get_arrays(0)
		if with_colour:
			var cols: PackedColorArray = got[Mesh.ARRAY_COLOR]
			expect_near(m.wear_at(cols[0]), 0.5, 0.0001, "with COLOR_0 the weight drives it")
			expect_near(m.wear_at(cols[1]), 0.0, 0.0001, "a low weight is low")
		else:
			expect(got[Mesh.ARRAY_COLOR] == null or (got[Mesh.ARRAY_COLOR] as PackedColorArray).is_empty(), "no COLOR_0 on the mesh")
			expect_near(m.wear_at(NO_COLOR), 0.3, 0.0001, "without it the uniform wear")


func test_shader_reads_the_baked_weight_and_the_gain() -> void:
	var code: String = (load(SHADER_FILE) as Shader).code
	expect(code.contains("baked.a < 0.5 ? clamp(baked.r * wear_gain, 0.0, 1.0) : wear"), "the shader's rule matches wear_at")
	expect(code.contains("uniform float edge_wear"), "the shader-side edge term")
	expect(not code.contains("wear_here) * ") and not code.contains("ALBEDO = mix("), "wear never reaches the albedo colour")


func test_wear_amounts_are_ordered_by_role() -> void:
	var hull: TexturedRoleMaterial = RoleMaterial.lookup("hull_metal") as TexturedRoleMaterial
	var control: TexturedRoleMaterial = RoleMaterial.lookup("control_interface") as TexturedRoleMaterial
	var deck: TexturedRoleMaterial = RoleMaterial.lookup("deck") as TexturedRoleMaterial
	expect(hull.wear_gain < deck.wear_gain and hull.wear_gain < control.wear_gain, "hull walls the least")
	expect(control.wear_gain >= deck.wear_gain, "control frames the most")
	expect(control.edge_wear > hull.edge_wear, "the edge term is strongest on control frames")
	for m: TexturedRoleMaterial in [hull, control, deck]:
		expect_near(float(m.get_shader_parameter(&"wear_gain")), m.wear_gain, 0.0001, "gain reaches the shader")
		expect_near(float(m.get_shader_parameter(&"edge_wear")), m.edge_wear, 0.0001, "edge wear reaches the shader")
