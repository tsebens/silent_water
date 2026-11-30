extends TestCase
## The yeti crab DecorationDef: found by the registry, a spawner for the vent field at 150 to 250 m.

const PATH: String = "res://assets/decorations/yeti_crab.tres"


func _def() -> SpawnerDef:
	return load(PATH) as SpawnerDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"yeti_crab":
			found = true
	expect(found, "registry lists yeti_crab")


func test_is_a_non_colliding_spawner_with_a_scene() -> void:
	var d: SpawnerDef = _def()
	expect(d != null, "loads as a SpawnerDef")
	expect_eq(d.kind, DecorationDef.Kind.SPAWNER)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has the spawner scene")
	expect(d.creature_count > 0 and d.creature_count <= 6, "a few crabs")


func test_biome_exists() -> void:
	for b: StringName in _def().biomes:
		expect(ResourceLoader.exists("res://assets/biomes/%s.tres" % b), "biome %s defined" % b)


func test_fits_vent_field_at_150_to_250_m() -> void:
	var d: SpawnerDef = _def()
	expect(d.fits(&"vent_field", &"flat", 5.0, 150.0), "150 m")
	expect(d.fits(&"vent_field", &"flat", 5.0, 250.0), "250 m")


func test_rejects_other_biomes_and_depths() -> void:
	var d: SpawnerDef = _def()
	expect(not d.fits(&"reef", &"flat", 5.0, 200.0), "not reef")
	expect(not d.fits(&"vent_field", &"flat", 5.0, 100.0), "too shallow")
	expect(not d.fits(&"vent_field", &"flat", 5.0, 251.0), "too deep")
