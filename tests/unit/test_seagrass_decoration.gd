extends TestCase
## The seagrass DecorationDef: found by the registry, fits mud_flat at 0 to 30 m and nothing else.

const PATH: String = "res://assets/decorations/seagrass.tres"


func _def() -> DecorationDef:
	return load(PATH) as DecorationDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"seagrass":
			found = true
	expect(found, "registry lists seagrass")


func test_is_a_non_colliding_biotic_prop_with_a_scene() -> void:
	var d: DecorationDef = _def()
	expect(d != null, "loads")
	expect_eq(d.kind, DecorationDef.Kind.BIOTIC_PROP)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has a scene")
	expect(d.landforms.is_empty(), "no landform limit")


func test_fits_mud_flat_at_0_to_30_m() -> void:
	var d: DecorationDef = _def()
	expect(d.fits(&"mud_flat", &"flat", 5.0, 0.0), "mud_flat at 0 m")
	expect(d.fits(&"mud_flat", &"slope", 10.0, 20.0), "mud_flat at 20 m")
	expect(d.fits(&"mud_flat", &"flat", 5.0, 30.0), "mud_flat at 30 m")


func test_rejects_other_biomes_and_depths() -> void:
	var d: DecorationDef = _def()
	expect(not d.fits(&"abyssal_plain", &"flat", 5.0, 10.0), "other biome")
	expect(not d.fits(&"mud_flat", &"flat", 5.0, 30.5), "too deep")
	expect(not d.fits(&"mud_flat", &"flat", 5.0, -1.0), "above the surface")
