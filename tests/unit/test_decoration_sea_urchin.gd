extends TestCase
## The sea urchin DecorationDef: found by the registry, fits hard ground, sediment plain and reef at 0 to 100 m.

const PATH: String = "res://assets/decorations/sea_urchin.tres"


func _def() -> DecorationDef:
	return load(PATH) as DecorationDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"sea_urchin":
			found = true
	expect(found, "registry lists sea_urchin")


func test_is_a_non_colliding_biotic_prop_with_a_scene() -> void:
	var d: DecorationDef = _def()
	expect(d != null, "loads")
	expect_eq(d.kind, DecorationDef.Kind.BIOTIC_PROP)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has a scene")
	expect(d.landforms.is_empty(), "no landform limit")


func test_fits_its_biomes_at_0_to_100_m() -> void:
	var d: DecorationDef = _def()
	for b: StringName in [&"hard_ground", &"sediment_plain", &"reef"]:
		expect(d.fits(b, &"flat", 5.0, 0.0), "%s at 0 m" % b)
		expect(d.fits(b, &"flat", 5.0, 100.0), "%s at 100 m" % b)


func test_rejects_other_biomes_and_depths() -> void:
	var d: DecorationDef = _def()
	expect(not d.fits(&"abyssal_plain", &"flat", 5.0, 10.0), "other biome")
	expect(not d.fits(&"reef", &"flat", 5.0, 100.5), "too deep")
	expect(not d.fits(&"reef", &"flat", 5.0, -1.0), "above the surface")
