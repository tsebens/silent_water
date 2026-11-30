extends TestCase
## The sea_cucumber DecorationDef: found by the registry, a spawner for mud flat and sediment plain at 100 to 250 m.

const PATH: String = "res://assets/decorations/sea_cucumber.tres"


func _def() -> SpawnerDef:
	return load(PATH) as SpawnerDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"sea_cucumber":
			found = true
	expect(found, "registry lists sea_cucumber")


func test_is_a_non_colliding_spawner_with_a_scene() -> void:
	var d: SpawnerDef = _def()
	expect(d != null, "loads as a SpawnerDef")
	expect_eq(d.kind, DecorationDef.Kind.SPAWNER)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has the spawner scene")
	expect(d.creature_count > 0, "a few cucumbers")
	expect(d.density <= 0.01, "low density")


func test_biomes_exist_under_assets_biomes() -> void:
	for b: StringName in _def().biomes:
		expect(ResourceLoader.exists("res://assets/biomes/%s.tres" % b), "biome %s defined" % b)


func test_filters_by_biome_and_depth() -> void:
	var d: SpawnerDef = _def()
	for b: StringName in [&"mud_flat", &"sediment_plain"]:
		expect(d.fits(b, &"flat", 5.0, 100.0), "%s at 100 m" % b)
		expect(d.fits(b, &"flat", 5.0, 250.0), "%s at 250 m" % b)
		expect(not d.fits(b, &"flat", 5.0, 99.0), "%s not at 99 m" % b)
		expect(not d.fits(b, &"flat", 5.0, 251.0), "%s not at 251 m" % b)
	expect(not d.fits(&"reef", &"flat", 5.0, 150.0), "other biome")
	expect(not d.fits(&"mud_flat", &"steep", 60.0, 150.0), "too steep")
