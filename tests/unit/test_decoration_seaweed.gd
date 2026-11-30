extends TestCase
## The seaweed DecorationDef: found by the registry, fits reef and hard_ground at 0 to 50 m, and its placed scene sways.

const PATH: String = "res://assets/decorations/seaweed.tres"


func _def() -> DecorationDef:
	return load(PATH) as DecorationDef


func _ids(list: Array[DecorationDef]) -> Array[StringName]:
	var out: Array[StringName] = []
	for d: DecorationDef in list:
		out.append(d.id)
	return out


func test_registry_lists_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	expect(_ids(reg.entries()).has(&"seaweed"), "registry lists seaweed")


func test_is_a_non_colliding_biotic_prop_with_a_scene() -> void:
	var d: DecorationDef = _def()
	expect(d != null, "loads")
	expect_eq(d.id, &"seaweed")
	expect_eq(d.kind, DecorationDef.Kind.BIOTIC_PROP)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has a scene")


func test_find_by_biome_and_depth() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	expect(_ids(reg.find(&"reef", &"flat", 5.0, 20.0)).has(&"seaweed"), "reef at 20 m")
	expect(not _ids(reg.find(&"reef", &"flat", 5.0, 80.0)).has(&"seaweed"), "not reef at 80 m")
	expect(_ids(reg.find(&"hard_ground", &"flat", 5.0, 20.0)).has(&"seaweed"), "hard_ground at 20 m")


func test_rejects_other_biomes_and_steep_slopes() -> void:
	var d: DecorationDef = _def()
	expect(not d.fits(&"abyssal_plain", &"flat", 5.0, 10.0), "other biome")
	expect(not d.fits(&"reef", &"slope", 45.0, 20.0), "too steep on reef")
	expect(not d.fits(&"hard_ground", &"slope", 45.0, 20.0), "too steep on hard_ground")


func test_placed_scene_has_sway_under_the_seaweed() -> void:
	var root: Node = (d_scene()).instantiate()
	var sway: Node = root.get_node_or_null("SeaweedSway")
	expect(sway != null, "has SeaweedSway")
	expect(sway is SeaweedSway, "is a SeaweedSway")
	expect(sway.get_parent() == root, "parent is the seaweed instance")
	expect(root.scene_file_path == "" or root.get_child_count() > 1, "seaweed model instanced")
	root.free()


func d_scene() -> PackedScene:
	return _def().scene
