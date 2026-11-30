extends TestCase
## The lions_mane_jelly DecorationDef: found by the registry, a non-colliding spawner at 50 to 150 m in every biome.

const PATH: String = "res://assets/decorations/lions_mane_jelly.tres"
const BIOMES: Array[StringName] = [&"reef", &"hard_ground", &"mud_flat", &"sediment_plain", &"vent_field"]


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"lions_mane_jelly":
			found = true
	expect(found, "registry lists lions_mane_jelly")


func test_is_a_low_density_non_colliding_spawner() -> void:
	var d: SpawnerDef = load(PATH) as SpawnerDef
	expect(d != null, "loads as a SpawnerDef")
	expect_eq(d.kind, DecorationDef.Kind.SPAWNER)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has the spawner scene")
	expect(d.density <= 0.001, "low density")


func test_fits_every_biome_at_50_to_150_m_only() -> void:
	var d: SpawnerDef = load(PATH) as SpawnerDef
	for b: StringName in BIOMES:
		expect(d.fits(b, &"flat", 5.0, 50.0), "%s at 50 m" % b)
		expect(d.fits(b, &"steep", 80.0, 150.0), "%s at 150 m" % b)
		expect(not d.fits(b, &"flat", 5.0, 0.0), "%s not at 0 m" % b)
		expect(not d.fits(b, &"flat", 5.0, 200.0), "%s not at 200 m" % b)
