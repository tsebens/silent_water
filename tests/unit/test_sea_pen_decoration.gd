extends TestCase
## The sea pen DecorationDef: found by the registry, fits mud_flat at 100 to 250 m and nothing else; its placed scene
## carries the sway node.

const PATH: String = "res://assets/decorations/sea_pen.tres"


func _def() -> DecorationDef:
	return load(PATH) as DecorationDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"sea_pen":
			found = true
	expect(found, "registry lists sea_pen")


func test_registry_find_by_depth() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var ids: Array[StringName] = []
	for d: DecorationDef in reg.find(&"mud_flat", &"flat", 5.0, 150.0):
		ids.append(d.id)
	expect(ids.has(&"sea_pen"), "found at 150 m")
	for depth: float in [50.0, 300.0]:
		ids.clear()
		for d: DecorationDef in reg.find(&"mud_flat", &"flat", 5.0, depth):
			ids.append(d.id)
		expect(not ids.has(&"sea_pen"), "not found at %d m" % int(depth))


func test_is_a_non_colliding_biotic_prop_with_a_scene() -> void:
	var d: DecorationDef = _def()
	expect(d != null, "loads")
	expect_eq(d.kind, DecorationDef.Kind.BIOTIC_PROP)
	expect(not d.collides, "does not collide")
	expect(d.random_yaw, "random yaw")
	expect(d.scene != null, "has a scene")


func test_rejects_other_biomes_and_depths() -> void:
	var d: DecorationDef = _def()
	expect(d.fits(&"mud_flat", &"flat", 5.0, 100.0), "100 m")
	expect(d.fits(&"mud_flat", &"flat", 5.0, 250.0), "250 m")
	expect(not d.fits(&"hard_ground", &"flat", 5.0, 150.0), "other biome")
	expect(not d.fits(&"mud_flat", &"flat", 5.0, 99.0), "too shallow")
	expect(not d.fits(&"mud_flat", &"flat", 5.0, 251.0), "too deep")
	expect(not d.fits(&"mud_flat", &"flat", 40.0, 150.0), "too steep")


func test_placed_scene_has_the_sway_node() -> void:
	var n: Node = (_def().scene as PackedScene).instantiate()
	expect(n.get_node_or_null("SeaweedSway") != null, "sway node")
	n.free()
