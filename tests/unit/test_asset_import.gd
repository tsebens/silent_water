extends TestCase
## The shared post-import logic (assets/import/vertex_color_fix.gd, called by vertex_color_import.gd) turns on
## vertex_color_use_as_albedo for every surface of an imported asset.



func _mesh_instance(material: Material) -> MeshInstance3D:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	return mi


func test_sets_vertex_colour_flag_on_existing_material() -> void:
	var root: Node3D = Node3D.new()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	expect(not mat.vertex_color_use_as_albedo, "flag starts off")
	var mi: MeshInstance3D = _mesh_instance(mat)
	var holder: Node3D = Node3D.new()
	root.add_child(holder)
	holder.add_child(mi)  # nested, to check the walk recurses
	VertexColorFix.apply(root)
	var out: BaseMaterial3D = mi.mesh.surface_get_material(0) as BaseMaterial3D
	expect(out != null and out.vertex_color_use_as_albedo, "flag set on the material")
	root.free()


func test_gives_untextured_surface_a_material_that_shows_colours() -> void:
	var root: Node3D = Node3D.new()
	var mi: MeshInstance3D = _mesh_instance(null)
	root.add_child(mi)
	VertexColorFix.apply(root)
	var out: BaseMaterial3D = mi.mesh.surface_get_material(0) as BaseMaterial3D
	expect(out != null and out.vertex_color_use_as_albedo, "default material created with the flag")
	root.free()


func test_external_material_is_kept_and_not_given_vertex_colours() -> void:
	var path: String = "user://test_asset_import_custom.tres"
	var custom: StandardMaterial3D = StandardMaterial3D.new()
	custom.albedo_color = Color(0.2, 0.4, 0.6)
	custom.resource_name = "interior_panel"  # a role name: still not replaced, because it is external
	expect(ResourceSaver.save(custom, path) == OK, "custom material saved")
	var ext: StandardMaterial3D = load(path) as StandardMaterial3D
	expect(not ext.resource_path.is_empty(), "loaded material is an external resource")
	var root: Node3D = Node3D.new()
	var mi: MeshInstance3D = _mesh_instance(ext)
	root.add_child(mi)
	VertexColorFix.apply(root)
	var out: BaseMaterial3D = mi.mesh.surface_get_material(0) as BaseMaterial3D
	expect(out == ext, "the external material is still the surface's material")
	expect(not out.vertex_color_use_as_albedo, "no vertex-colour albedo added")
	expect(out.albedo_color.is_equal_approx(Color(0.2, 0.4, 0.6)), "albedo untouched")
	root.free()
	DirAccess.remove_absolute(path)


func test_surface_overridden_to_another_role_takes_it_others_keep_theirs() -> void:
	var role_path: String = ""
	for f: String in DirAccess.get_files_at(RoleMaterial.ROLES_DIR):
		if f.ends_with(".tres"):
			role_path = RoleMaterial.ROLES_DIR + f
			break
	expect(not role_path.is_empty(), "a role file exists")
	var role: Material = load(role_path) as Material
	var named: Material = RoleMaterial.lookup_any(role_path.get_file().get_basename())
	var root: Node3D = Node3D.new()
	var overridden: MeshInstance3D = _mesh_instance(role)  # what Use External with a role .tres yields
	var by_name: StandardMaterial3D = StandardMaterial3D.new()
	by_name.resource_name = role_path.get_file().get_basename()
	var plain: MeshInstance3D = _mesh_instance(by_name)
	var bare: MeshInstance3D = _mesh_instance(null)
	for m: MeshInstance3D in [overridden, plain, bare]:
		root.add_child(m)
	VertexColorFix.apply(root)
	expect(overridden.mesh.surface_get_material(0) == role, "override takes the other role")
	if named != null:
		expect(plain.mesh.surface_get_material(0) == named, "surface without override gets its own role")
	var out: BaseMaterial3D = bare.mesh.surface_get_material(0) as BaseMaterial3D
	expect(out != null and out.vertex_color_use_as_albedo, "surface with no role shows vertex colours")
	root.free()
