extends TestCase
## The stingray DecorationDef: found by the registry, a spawner for mud flat and sediment plain at 0 to 100 m.

const PATH: String = "res://assets/decorations/stingray.tres"


func _def() -> SpawnerDef:
	return load(PATH) as SpawnerDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"stingray":
			found = true
	expect(found, "registry lists stingray")


func test_is_a_non_colliding_spawner_with_a_scene() -> void:
	var d: SpawnerDef = _def()
	expect(d != null, "loads as a SpawnerDef")
	expect_eq(d.kind, DecorationDef.Kind.SPAWNER)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has the spawner scene")
	expect(d.creature_count > 0 and d.creature_count <= 2, "a few stingrays")
	expect(d.density <= 0.01, "low density")


func test_biomes_exist_under_assets_biomes() -> void:
	var d: SpawnerDef = _def()
	for b: StringName in d.biomes:
		expect(ResourceLoader.exists("res://assets/biomes/%s.tres" % b), "biome %s defined" % b)


func test_fits_mud_flat_and_sediment_plain_at_0_to_100_m() -> void:
	var d: SpawnerDef = _def()
	expect(d.fits(&"mud_flat", &"flat", 5.0, 0.0), "mud flat at 0 m")
	expect(d.fits(&"sediment_plain", &"flat", 5.0, 100.0), "sediment plain at 100 m")


func test_rejects_other_biomes_and_depths() -> void:
	var d: SpawnerDef = _def()
	expect(not d.fits(&"reef", &"flat", 5.0, 10.0), "other biome")
	expect(not d.fits(&"mud_flat", &"flat", 5.0, 100.5), "too deep")
	expect(not d.fits(&"mud_flat", &"flat", 5.0, -1.0), "above the surface")
