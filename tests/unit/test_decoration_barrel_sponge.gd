extends TestCase
## The barrel sponge DecorationDef: found by the registry, fits hard ground and reef at 20 to 150 m and nothing else.

const PATH: String = "res://assets/decorations/barrel_sponge.tres"


func _def() -> DecorationDef:
	return load(PATH) as DecorationDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"barrel_sponge":
			found = true
	expect(found, "registry lists barrel_sponge")


func test_is_a_non_colliding_biotic_prop_with_a_scene() -> void:
	var d: DecorationDef = _def()
	expect(d != null, "loads")
	expect_eq(d.kind, DecorationDef.Kind.BIOTIC_PROP)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has a scene")
	expect(d.landforms.is_empty(), "no landform limit")


func test_fits_hard_ground_and_reef_at_20_to_150_m() -> void:
	var d: DecorationDef = _def()
	for biome: StringName in [&"hard_ground", &"reef"]:
		expect(d.fits(biome, &"flat", 5.0, 20.0), "%s at 20 m" % biome)
		expect(d.fits(biome, &"flat", 5.0, 80.0), "%s at 80 m" % biome)
		expect(d.fits(biome, &"flat", 5.0, 150.0), "%s at 150 m" % biome)


func test_rejects_other_biomes_and_depths() -> void:
	var d: DecorationDef = _def()
	expect(not d.fits(&"abyssal_plain", &"flat", 5.0, 100.0), "other biome")
	expect(not d.fits(&"reef", &"flat", 5.0, 19.0), "too shallow")
	expect(not d.fits(&"hard_ground", &"flat", 5.0, 150.5), "too deep")
