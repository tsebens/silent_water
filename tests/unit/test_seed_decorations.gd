extends TestCase
## The seed decoration entries: each loads, names an existing scene, and fits at least one biome.

const IDS: Array[StringName] = [&"anemone", &"sea_star", &"crab", &"seaweed"]
const BIOMES: Array[StringName] = [&"reef", &"hard_ground", &"sediment_plain", &"mud_flat", &"vent_field"]


func test_entries_load_and_fit_a_biome() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	for id: StringName in IDS:
		var def: DecorationDef = null
		for d: DecorationDef in reg.entries():
			if d.id == id:
				def = d
		expect(def != null, "registry lists %s" % id)
		if def == null:
			continue
		expect(def.scene != null, "%s has a scene" % id)
		var fits: bool = false
		for b: StringName in BIOMES:
			if def.fits(b, &"flat", 5.0, 10.0):
				fits = true
		expect(fits, "%s fits a biome" % id)


func test_abiotic_rocks_cover_the_three_biomes() -> void:
	for b: StringName in [&"sediment_plain", &"hard_ground", &"vent_field"]:
		var found: bool = false
		for d: DecorationDef in DecorationRegistry.load_dir().find(b, &"footslope", 5.0, 100.0):
			if d.kind == DecorationDef.Kind.ABIOTIC_PROP:
				found = true
		expect(found, "an abiotic prop for %s" % b)
