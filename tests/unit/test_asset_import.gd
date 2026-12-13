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


const _DIR: String = "user://test_wear_import"


func _clean() -> void:
	VertexColorFix.map_loader = Callable()
	if not DirAccess.dir_exists_absolute(_DIR):
		return
	for sub: String in ["", "/materials"]:
		if not DirAccess.dir_exists_absolute(_DIR + sub):
			continue
		for f: String in DirAccess.get_files_at(_DIR + sub):
			DirAccess.remove_absolute("%s%s/%s" % [_DIR, sub, f])
	DirAccess.remove_absolute(_DIR + "/materials")
	DirAccess.remove_absolute(_DIR)


## A fixture part: <_DIR>/<part>.glb (never read) with the given map kinds beside it.
func _fixture(part: String, kinds: Array[String]) -> String:
	_clean()
	DirAccess.make_dir_recursive_absolute(_DIR)
	var img: Image = Image.create(4, 4, false, Image.FORMAT_RGB8)
	VertexColorFix.map_loader = _load_png
	for k: String in kinds:
		img.save_png("%s/%s_%s.png" % [_DIR, part, k])
	return "%s/%s.glb" % [_DIR, part]


func _load_png(path: String) -> Texture2D:
	return ImageTexture.create_from_image(Image.load_from_file(path))


func _surface_named(role: String) -> MeshInstance3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.resource_name = role
	return _mesh_instance(m)


func test_part_with_maps_gets_material_instance_of_the_look() -> void:
	var glb: String = _fixture("hatch", ["normal", "ao", "edges"])
	var root: Node3D = Node3D.new()
	var mi: MeshInstance3D = _surface_named("control_interface")
	root.add_child(mi)
	VertexColorFix.apply(root, glb)
	var out: MaterialInstance = mi.mesh.surface_get_material(0) as MaterialInstance
	expect(out != null, "surface has a MaterialInstance")
	if out != null:
		expect(out.parent == VertexColorFix.look_for("control_interface"), "parent is the role's look")
		expect(out.overrides.has(&"baked_normal") and out.overrides.has(&"ao_map") and out.overrides.has(&"edge_map"), "three map overrides")
		expect(out.overrides.size() == 3, "only the maps are overridden")
		expect(out.resource_path == _DIR + "/materials/hatch_control_interface.tres", "instance file path")
	expect(FileAccess.file_exists(_DIR + "/materials/hatch_control_interface.tres"), "instance file written")
	root.free()
	_clean()


func test_hull_takes_the_grey_coat_when_the_part_has_a_packed_wear_map() -> void:
	var glb: String = _fixture("plate", ["normal", "ao", "edges", "wear"])
	var root: Node3D = Node3D.new()
	var hull: MeshInstance3D = _surface_named("hull_metal")
	root.add_child(hull)
	VertexColorFix.apply(root, glb)
	var coat: MaterialInstance = hull.mesh.surface_get_material(0) as MaterialInstance
	expect(coat != null, "the hull surface has a MaterialInstance")
	if coat != null:
		expect(coat.parent != null and coat.parent.resource_path.ends_with("looks/coat_grey.tres"), "its parent is the grey coat")
		expect(coat.overrides.has(&"wear_map") and coat.overrides.size() == 1, "only the packed wear map is overridden")
	root.free()
	_clean()


func test_hull_without_a_packed_wear_map_keeps_the_steel_look() -> void:
	var glb: String = _fixture("plate", ["normal", "ao", "edges"])
	var root: Node3D = Node3D.new()
	var hull: MeshInstance3D = _surface_named("hull_metal")
	root.add_child(hull)
	VertexColorFix.apply(root, glb)
	var steel: MaterialInstance = hull.mesh.surface_get_material(0) as MaterialInstance
	expect(steel != null, "the hull surface has a MaterialInstance")
	if steel != null:
		expect(steel.parent != null and steel.parent.resource_path.ends_with("looks/painted_steel.tres"), "its parent is the steel look")
		expect(steel.overrides.size() == 3 and steel.overrides.has(&"edge_map"), "the three maps are overridden")
	root.free()
	_clean()


func test_part_that_names_a_coat_look_gets_it_with_the_packed_wear_map() -> void:
	var glb: String = _fixture("collar", ["normal", "ao", "edges", "wear"])
	var f: FileAccess = FileAccess.open(_DIR + "/collar_looks.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"hull_metal": "coat_grey"}))
	f.close()
	var root: Node3D = Node3D.new()
	var flange: MeshInstance3D = _surface_named("hull_metal")
	var drum: MeshInstance3D = _surface_named("control_interface")
	root.add_child(flange)
	root.add_child(drum)
	VertexColorFix.apply(root, glb)
	var coat: MaterialInstance = flange.mesh.surface_get_material(0) as MaterialInstance
	expect(coat != null, "the named surface has a MaterialInstance")
	if coat != null:
		expect(coat.parent != null and coat.parent.resource_path.ends_with("looks/coat_grey.tres"), "its parent is the look the part names")
		expect(coat.overrides.has(&"wear_map") and coat.overrides.size() == 1, "only the packed wear map is overridden")
	var paint: MaterialInstance = drum.mesh.surface_get_material(0) as MaterialInstance
	expect(paint != null and paint.parent == VertexColorFix.look_for("control_interface"), "a role the part does not name keeps its own look")
	root.free()
	_clean()


func test_existing_instance_file_is_not_overwritten() -> void:
	var glb: String = _fixture("hatch", ["normal", "ao", "edges"])
	DirAccess.make_dir_recursive_absolute(_DIR + "/materials")
	var path: String = _DIR + "/materials/hatch_control_interface.tres"
	var mine: MaterialInstance = MaterialInstance.new()
	mine.parent = VertexColorFix.look_for("control_interface")
	mine.overrides = {&"tile": 9.0}
	expect(ResourceSaver.save(mine, path) == OK, "tweaked instance saved")
	var root: Node3D = Node3D.new()
	var mi: MeshInstance3D = _surface_named("control_interface")
	root.add_child(mi)
	VertexColorFix.apply(root, glb)
	var out: MaterialInstance = mi.mesh.surface_get_material(0) as MaterialInstance
	expect(out != null and out.resource_path == path, "existing file assigned")
	expect(out != null and out.overrides.size() == 1 and out.overrides.get(&"tile") == 9.0, "its tweak kept")
	root.free()
	_clean()


func test_part_without_all_maps_is_unchanged() -> void:
	var glb: String = _fixture("hatch", ["normal", "ao"])
	var root: Node3D = Node3D.new()
	var mi: MeshInstance3D = _surface_named("control_interface")
	root.add_child(mi)
	VertexColorFix.apply(root, glb)
	var out: Material = mi.mesh.surface_get_material(0)
	expect(not (out is MaterialInstance), "no instance without the full set of maps")
	expect(out == RoleMaterial.lookup_any("control_interface"), "keeps the projected role material")
	expect(not FileAccess.file_exists(_DIR + "/materials/hatch_control_interface.tres"), "no file written")
	root.free()
	_clean()


func test_role_without_a_look_is_unchanged_even_with_maps() -> void:
	var glb: String = _fixture("hatch", ["normal", "ao", "edges"])
	var root: Node3D = Node3D.new()
	var mi: MeshInstance3D = _surface_named("button")
	root.add_child(mi)
	VertexColorFix.apply(root, glb)
	expect(not (mi.mesh.surface_get_material(0) is MaterialInstance), "no look, no instance")
	root.free()
	_clean()


func test_import_dock_override_wins_over_the_instance() -> void:
	var glb: String = _fixture("hatch", ["normal", "ao", "edges"])
	var path: String = _DIR + "/custom.tres"
	var custom: StandardMaterial3D = StandardMaterial3D.new()
	custom.resource_name = "control_interface"
	expect(ResourceSaver.save(custom, path) == OK, "custom saved")
	var ext: Material = load(path) as Material
	var root: Node3D = Node3D.new()
	var mi: MeshInstance3D = _mesh_instance(ext)
	root.add_child(mi)
	VertexColorFix.apply(root, glb)
	expect(mi.mesh.surface_get_material(0) == ext, "the override stays")
	expect(not FileAccess.file_exists(_DIR + "/materials/hatch_control_interface.tres"), "no instance written")
	root.free()
	_clean()
