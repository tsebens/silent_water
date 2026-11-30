extends TestCase
## The vent_mussel_bed DecorationDef: found by the registry, a non-colliding biotic prop for the vent field at 150 to 250 m.

const PATH: String = "res://assets/decorations/vent_mussel_bed.tres"


func _def() -> DecorationDef:
	return load(PATH) as DecorationDef


func test_registry_finds_it() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for d: DecorationDef in reg.entries():
		if d.id == &"vent_mussel_bed":
			found = true
	expect(found, "registry lists vent_mussel_bed")


func test_is_a_non_colliding_biotic_prop_with_a_scene() -> void:
	var d: DecorationDef = _def()
	expect(d != null, "loads")
	expect_eq(d.kind, DecorationDef.Kind.BIOTIC_PROP)
	expect(not d.collides, "does not collide")
	expect(d.scene != null, "has a scene")


func test_fits_the_vent_field_at_150_to_250_m() -> void:
	var d: DecorationDef = _def()
	expect(d.fits(&"vent_field", &"flat", 5.0, 150.0), "vent_field at 150 m")
	expect(d.fits(&"vent_field", &"flat", 5.0, 200.0), "vent_field at 200 m")
	expect(d.fits(&"vent_field", &"flat", 5.0, 250.0), "vent_field at 250 m")


func test_rejects_other_biomes_and_depths() -> void:
	var d: DecorationDef = _def()
	expect(not d.fits(&"hard_ground", &"flat", 5.0, 200.0), "other biome")
	expect(not d.fits(&"vent_field", &"flat", 5.0, 140.0), "too shallow")
	expect(not d.fits(&"vent_field", &"flat", 5.0, 260.0), "too deep")
