extends TestCase
## DecorationRegistry: finds DecorationDefs in a folder tree, ignores other files, filters by place.

const DIR: String = "user://test_decoration_registry"


func _def(id: StringName, kind: DecorationDef.Kind, biomes: Array[StringName]) -> DecorationDef:
	var d: DecorationDef = DecorationDef.new()
	d.id = id
	d.kind = kind
	d.biomes = biomes
	return d


func _save(d: Resource, path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	ResourceSaver.save(d, path)


func before_each() -> void:
	_clean(DIR)


func after_each() -> void:
	_clean(DIR)


func _clean(dir: String) -> void:
	var da: DirAccess = DirAccess.open(dir)
	if da == null:
		return
	for sub: String in da.get_directories():
		_clean(dir.path_join(sub))
	for f: String in da.get_files():
		da.remove(f)
	DirAccess.remove_absolute(dir)


func test_finds_in_subfolders_and_ignores_non_defs() -> void:
	_save(_def(&"rock", DecorationDef.Kind.ABIOTIC_PROP, [&"reef"]), DIR + "/rock.tres")
	_save(_def(&"coral", DecorationDef.Kind.BIOTIC_PROP, [&"reef"]), DIR + "/deep/sub/coral.tres")
	_save(Resource.new(), DIR + "/other.tres")
	var f: FileAccess = FileAccess.open(DIR + "/notes.txt", FileAccess.WRITE)
	f.store_string("hi")
	f.close()
	var reg: DecorationRegistry = DecorationRegistry.load_dir(DIR)
	expect_eq(reg.entries().size(), 2)


func test_missing_folder_is_empty() -> void:
	expect_eq(DecorationRegistry.load_dir(DIR + "/nope").entries().size(), 0)


func test_filters_biome_landform_slope() -> void:
	var a: DecorationDef = _def(&"a", DecorationDef.Kind.ABIOTIC_PROP, [&"reef"])
	a.landforms = [&"ridge"]
	a.slope_max = 30.0
	_save(a, DIR + "/a.tres")
	var reg: DecorationRegistry = DecorationRegistry.load_dir(DIR)
	expect_eq(reg.find(&"reef", &"ridge", 10.0, 0.0).size(), 1)
	expect_eq(reg.find(&"mud_flat", &"ridge", 10.0, 0.0).size(), 0, "wrong biome")
	expect_eq(reg.find(&"reef", &"valley", 10.0, 0.0).size(), 0, "wrong landform")
	expect_eq(reg.find(&"reef", &"ridge", 45.0, 0.0).size(), 0, "too steep")


func test_empty_landforms_means_any() -> void:
	_save(_def(&"a", DecorationDef.Kind.ABIOTIC_PROP, [&"reef"]), DIR + "/a.tres")
	var reg: DecorationRegistry = DecorationRegistry.load_dir(DIR)
	expect_eq(reg.find(&"reef", &"pit", 5.0, 0.0).size(), 1)


func test_depth_applies_to_biota_only() -> void:
	var rock: DecorationDef = _def(&"rock", DecorationDef.Kind.ABIOTIC_PROP, [&"reef"])
	rock.depth_min = 10.0
	rock.depth_max = 20.0
	var coral: DecorationDef = _def(&"coral", DecorationDef.Kind.BIOTIC_PROP, [&"reef"])
	coral.depth_min = 10.0
	coral.depth_max = 20.0
	var school: DecorationDef = _def(&"school", DecorationDef.Kind.SPAWNER, [&"reef"])
	school.depth_min = 10.0
	school.depth_max = 20.0
	_save(rock, DIR + "/rock.tres")
	_save(coral, DIR + "/coral.tres")
	_save(school, DIR + "/school.tres")
	var reg: DecorationRegistry = DecorationRegistry.load_dir(DIR)
	expect_eq(reg.find(&"reef", &"flat", 0.0, 100.0).size(), 1, "only the abiotic entry at 100 m")
	expect_eq(reg.find(&"reef", &"flat", 0.0, 15.0).size(), 3)


func test_added_file_is_found_without_code_change() -> void:
	_save(_def(&"a", DecorationDef.Kind.ABIOTIC_PROP, [&"reef"]), DIR + "/a.tres")
	expect_eq(DecorationRegistry.load_dir(DIR).entries().size(), 1)
	_save(_def(&"b", DecorationDef.Kind.ABIOTIC_PROP, [&"reef"]), DIR + "/more/b.tres")
	expect_eq(DecorationRegistry.load_dir(DIR).entries().size(), 2)
