extends TestCase
## A surface's orientation reaches the world role shader (M28.7).

const EXPECTED: Dictionary = {
	RoleSurface.Direction.POS_X: Vector3(1, 0, 0),
	RoleSurface.Direction.NEG_X: Vector3(-1, 0, 0),
	RoleSurface.Direction.POS_Y: Vector3(0, 1, 0),
	RoleSurface.Direction.NEG_Y: Vector3(0, -1, 0),
	RoleSurface.Direction.POS_Z: Vector3(0, 0, 1),
	RoleSurface.Direction.NEG_Z: Vector3(0, 0, -1),
}


func test_no_orientation_keeps_the_surface_parameters() -> void:
	var s: RoleSurface = TestSurface.make()
	expect(s.orientation == RoleSurface.Direction.NONE, "default is no orientation")
	expect(s.orientation_axis() == Vector3.ZERO, "no axis")
	var m: WorldRoleMaterial = WorldRoleMaterial.make(&"env_deep")
	m.surface = s
	expect(m.get_shader_parameter(&"surface_axis") == null, "no axis parameter")
	expect(m.get_shader_parameter(&"use_surface") == true, "surface still on")
	expect(m.get_shader_parameter(&"surface_detail") == s.detail, "detail as before")
	expect(is_equal_approx(float(m.get_shader_parameter(&"surface_tiling")), s.tiling), "tiling as before")


func test_each_orientation_maps_to_its_axis() -> void:
	for o: int in EXPECTED:
		var s: RoleSurface = TestSurface.make()
		s.orientation = o as RoleSurface.Direction
		var m: WorldRoleMaterial = WorldRoleMaterial.make(&"env_deep")
		m.surface = s
		expect(m.get_shader_parameter(&"surface_axis") == EXPECTED[o], "axis for orientation %d" % o)


func test_orientation_edit_reaches_the_material_and_clears() -> void:
	var s: RoleSurface = TestSurface.make()
	var m: WorldRoleMaterial = WorldRoleMaterial.make(&"env_deep")
	m.surface = s
	s.orientation = RoleSurface.Direction.NEG_Z
	s.emit_changed()
	expect(m.get_shader_parameter(&"surface_axis") == Vector3(0, 0, -1), "edit follows")
	s.orientation = RoleSurface.Direction.NONE
	s.emit_changed()
	expect(m.get_shader_parameter(&"surface_axis") == null, "cleared")
	m.surface = null
	expect(m.get_shader_parameter(&"surface_axis") == null, "no surface, no axis")
