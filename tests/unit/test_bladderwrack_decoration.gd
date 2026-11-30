extends TestCase
## The bladderwrack DecorationDef: found by the registry, fits hard_ground and sediment_plain at 0 to 15 m and nothing else.

const PATH: String = "res://assets/decorations/bladderwrack.tres"


func _def() -> DecorationDef:
	return load(PATH) as DecorationDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"bladderwrack":
			found = true
	expect(found, "registry lists bladderwrack")


func test_is_a_non_colliding_biotic_prop_with_a_scene() -> void:
	var d: DecorationDef = _def()
	expect(d != null, "loads")
	expect_eq(d.kind, DecorationDef.Kind.BIOTIC_PROP)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has a scene")
	expect(d.landforms.is_empty(), "no landform limit")


func test_fits_its_biomes_at_0_to_15_m() -> void:
	var d: DecorationDef = _def()
	expect(d.fits(&"hard_ground", &"flat", 5.0, 0.0), "hard_ground at 0 m")
	expect(d.fits(&"sediment_plain", &"flat", 5.0, 8.0), "sediment_plain at 8 m")
	expect(d.fits(&"hard_ground", &"flat", 5.0, 15.0), "hard_ground at 15 m")


func test_rejects_other_biomes_and_depths() -> void:
	var d: DecorationDef = _def()
	expect(not d.fits(&"abyssal_plain", &"flat", 5.0, 10.0), "other biome")
	expect(not d.fits(&"hard_ground", &"flat", 5.0, 15.5), "too deep")
	expect(not d.fits(&"hard_ground", &"flat", 5.0, -1.0), "above the surface")
