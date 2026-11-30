extends TestCase
## The feather_star DecorationDef: found by the registry, fits hard_ground at 50 to 250 m and nothing else.

const PATH: String = "res://assets/decorations/feather_star.tres"


func _def() -> DecorationDef:
	return load(PATH) as DecorationDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"feather_star":
			found = true
	expect(found, "registry lists feather_star")


func test_is_a_non_colliding_biotic_prop_with_a_scene() -> void:
	var d: DecorationDef = _def()
	expect(d != null, "loads")
	expect_eq(d.kind, DecorationDef.Kind.BIOTIC_PROP)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has a scene")
	expect(d.landforms.is_empty(), "no landform limit")


func test_fits_its_biome_at_50_to_250_m() -> void:
	var d: DecorationDef = _def()
	expect(d.fits(&"hard_ground", &"flat", 5.0, 50.0), "hard_ground at 50 m")
	expect(d.fits(&"hard_ground", &"flat", 5.0, 150.0), "hard_ground at 150 m")
	expect(d.fits(&"hard_ground", &"flat", 5.0, 250.0), "hard_ground at 250 m")


func test_rejects_other_biomes_and_depths() -> void:
	var d: DecorationDef = _def()
	expect(not d.fits(&"abyssal_plain", &"flat", 5.0, 100.0), "other biome")
	expect(not d.fits(&"sediment_plain", &"flat", 5.0, 100.0), "sediment is not its biome")
	expect(not d.fits(&"hard_ground", &"flat", 5.0, 49.0), "too shallow")
	expect(not d.fits(&"hard_ground", &"flat", 5.0, 251.0), "too deep")
