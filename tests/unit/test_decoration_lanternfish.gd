extends TestCase
## The lanternfish DecorationDef: found by the registry, a spawner for every biome at 150 to 250 m.

const PATH: String = "res://assets/decorations/lanternfish.tres"
const BIOMES: Array[StringName] = [&"reef", &"hard_ground", &"mud_flat", &"sediment_plain", &"vent_field"]


func _def() -> SpawnerDef:
	return load(PATH) as SpawnerDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"lanternfish":
			found = true
	expect(found, "registry lists lanternfish")


func test_is_a_non_colliding_spawner_with_a_scene() -> void:
	var d: SpawnerDef = _def()
	expect(d != null, "loads as a SpawnerDef")
	expect_eq(d.kind, DecorationDef.Kind.SPAWNER)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has the spawner scene")
	expect(d.creature_count > 0 and d.creature_count <= 30, "a shoal")


func test_biomes_exist_under_assets_biomes() -> void:
	var d: SpawnerDef = _def()
	expect_eq(d.biomes.size(), BIOMES.size())
	for b: StringName in d.biomes:
		expect(ResourceLoader.exists("res://assets/biomes/%s.tres" % b), "biome %s defined" % b)


func test_fits_every_biome_at_150_to_250_m() -> void:
	var d: SpawnerDef = _def()
	for b: StringName in BIOMES:
		expect(d.fits(b, &"flat", 5.0, 150.0), "%s at 150 m" % b)
		expect(d.fits(b, &"flat", 5.0, 250.0), "%s at 250 m" % b)


func test_rejects_other_depths_and_biomes() -> void:
	var d: SpawnerDef = _def()
	expect(not d.fits(&"reef", &"flat", 5.0, 149.0), "too shallow")
	expect(not d.fits(&"reef", &"flat", 5.0, 251.0), "too deep")
	expect(not d.fits(&"open_water", &"flat", 5.0, 200.0), "unknown biome")
