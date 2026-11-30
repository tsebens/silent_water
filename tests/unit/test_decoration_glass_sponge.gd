extends TestCase
## The glass sponge DecorationDef: found by the registry, fits hard_ground and sediment_plain at 150 to 250 m only.

const PATH: String = "res://assets/decorations/glass_sponge.tres"


func _def() -> DecorationDef:
	return load(PATH) as DecorationDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"glass_sponge":
			found = true
	expect(found, "registry lists glass_sponge")


func test_is_a_non_colliding_biotic_prop_with_a_scene() -> void:
	var d: DecorationDef = _def()
	expect(d != null, "loads")
	expect_eq(d.kind, DecorationDef.Kind.BIOTIC_PROP)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has a scene")
	expect(d.landforms.is_empty(), "no landform limit")


func test_fits_its_biomes_at_150_to_250_m() -> void:
	var d: DecorationDef = _def()
	for biome: StringName in [&"hard_ground", &"sediment_plain"]:
		expect(d.fits(biome, &"flat", 5.0, 150.0), "%s at 150 m" % biome)
		expect(d.fits(biome, &"flat", 5.0, 200.0), "%s at 200 m" % biome)
		expect(d.fits(biome, &"flat", 5.0, 250.0), "%s at 250 m" % biome)


func test_rejects_other_biomes_and_depths() -> void:
	var d: DecorationDef = _def()
	expect(not d.fits(&"reef", &"flat", 5.0, 200.0), "other biome")
	expect(not d.fits(&"mud_flat", &"flat", 5.0, 200.0), "other biome")
	expect(not d.fits(&"hard_ground", &"flat", 5.0, 149.0), "too shallow")
	expect(not d.fits(&"sediment_plain", &"flat", 5.0, 251.0), "too deep")
