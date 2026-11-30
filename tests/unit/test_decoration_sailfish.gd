extends TestCase
## The sailfish DecorationDef: found by the registry, a spawner for every biome at 0 to 50 m.

const PATH: String = "res://assets/decorations/sailfish.tres"


func _def() -> SpawnerDef:
	return load(PATH) as SpawnerDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"sailfish":
			found = true
	expect(found, "registry lists sailfish")


func test_is_a_non_colliding_spawner_with_a_scene() -> void:
	var d: SpawnerDef = _def()
	expect(d != null, "loads as a SpawnerDef")
	expect_eq(d.kind, DecorationDef.Kind.SPAWNER)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has the spawner scene")
	expect(d.creature_count > 0 and d.creature_count <= 4, "a few sailfish")
	expect(d.density <= 0.01, "low density")


func test_biomes_exist_under_assets_biomes() -> void:
	var d: SpawnerDef = _def()
	for b: StringName in d.biomes:
		expect(ResourceLoader.exists("res://assets/biomes/%s.tres" % b), "biome %s defined" % b)


func test_covers_every_biome_under_assets_biomes() -> void:
	var d: SpawnerDef = _def()
	var dir: DirAccess = DirAccess.open("res://assets/biomes")
	var n: int = 0
	for f: String in dir.get_files():
		if f.ends_with(".tres"):
			n += 1
			expect(d.biomes.has(StringName(f.get_basename())), "biome %s listed" % f)
	expect(n > 0, "found biomes")
	expect_eq(d.biomes.size(), n)


func test_fits_any_biome_at_0_to_50_m() -> void:
	var d: SpawnerDef = _def()
	expect(d.fits(&"mud_flat", &"flat", 5.0, 0.0), "mud flat at 0 m")
	expect(d.fits(&"reef", &"flat", 5.0, 50.0), "reef at 50 m")


func test_rejects_other_biomes_and_depths() -> void:
	var d: SpawnerDef = _def()
	expect(not d.fits(&"open_void", &"flat", 5.0, 10.0), "other biome")
	expect(not d.fits(&"mud_flat", &"flat", 5.0, 50.5), "too deep")
	expect(not d.fits(&"mud_flat", &"flat", 5.0, -1.0), "above the surface")
