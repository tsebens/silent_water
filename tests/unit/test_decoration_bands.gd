extends TestCase
## Every biotic entry under assets/decorations/ carries the habitat and bands the life-by-depth-band concept (#1722) gives
## it. The table is held here as data and is the source: the entries are checked against it.

const BANDS: DepthBands = preload("res://assets/biota/depth_bands.tres")
const DEEPEST_M: float = 500.0

const B: DecorationDef.Habitat = DecorationDef.Habitat.BENTHIC
const D: DecorationDef.Habitat = DecorationDef.Habitat.DEMERSAL
const P: DecorationDef.Habitat = DecorationDef.Habitat.PELAGIC

## band -> habitat -> entry ids. Vent life is listed in the dim and dark rows; it follows the vent field below 100 m.
const TABLE: Dictionary = {
	&"sunlit": {
		B: [&"seagrass", &"bladderwrack", &"bullwhip_kelp", &"giant_kelp", &"seaweed", &"brain_coral", &"staghorn_coral",
			&"table_coral", &"pillar_coral", &"anemone", &"crab", &"hermit_crab", &"sea_star", &"sea_urchin", &"octopus"],
		D: [&"clownfish", &"blue_tang", &"angelfish", &"moray_eel", &"stingray", &"shark", &"sea_turtle"],
		P: [&"herring_school", &"sailfish", &"moon_jelly", &"lions_mane_jelly", &"cauliflower_jelly", &"black_sea_nettle",
			&"crystal_jelly"],
	},
	&"twilight": {
		B: [&"giant_kelp", &"seaweed", &"brain_coral", &"anemone", &"sea_fan", &"whip_coral", &"barrel_sponge",
			&"vase_sponge", &"feather_star", &"crab", &"hermit_crab", &"sea_star", &"sea_urchin", &"sea_cucumber",
			&"brittle_star", &"octopus"],
		D: [&"angelfish", &"blue_tang", &"moray_eel", &"stingray", &"shark"],
		P: [&"herring_school", &"moon_jelly", &"lions_mane_jelly", &"black_sea_nettle", &"crystal_jelly", &"squid"],
	},
	&"dim": {
		B: [&"anemone", &"sea_fan", &"whip_coral", &"barrel_sponge", &"vase_sponge", &"glass_sponge", &"sea_pen",
			&"feather_star", &"crab", &"sea_star", &"sea_urchin", &"sea_cucumber", &"brittle_star", &"giant_isopod",
			&"octopus", &"tube_worms", &"vent_mussel_bed", &"yeti_crab"],
		D: [],
		P: [&"squid", &"lanternfish", &"atolla_jelly"],
	},
	&"dark": {
		B: [&"glass_sponge", &"sea_pen", &"feather_star", &"sea_star", &"sea_cucumber", &"brittle_star", &"giant_isopod",
			&"tube_worms", &"vent_mussel_bed", &"yeti_crab"],
		D: [&"anglerfish"],
		P: [&"lanternfish", &"atolla_jelly"],
	},
}

## Exact narrowing the table gives inside a band: id -> deepest metres.
const NARROW: Dictionary = {&"giant_kelp": 40.0, &"brain_coral": 50.0}
## In the table but with no entry file yet (their arcs add them); the test checks them once they exist.
const NOT_YET: Array[StringName] = [&"anglerfish", &"octopus"]


func _entries() -> Dictionary:
	var out: Dictionary = {}
	for d: DecorationDef in DecorationRegistry.load_dir().entries():
		out[d.id] = d
	return out


## id -> [habitat, bands (ordered shallow to deep)] derived from [constant TABLE].
func _expected() -> Dictionary:
	var out: Dictionary = {}
	for band: StringName in BANDS.names:
		for hab: DecorationDef.Habitat in TABLE[band]:
			for id: StringName in TABLE[band][hab]:
				if not out.has(id):
					out[id] = [hab, []]
				expect_eq(out[id][0], hab, "%s keeps one habitat" % id)
				out[id][1].append(band)
	return out


func test_every_entry_matches_the_table() -> void:
	var entries: Dictionary = _entries()
	var table: Dictionary = _expected()
	for id: StringName in table:
		if not entries.has(id):
			expect(NOT_YET.has(id), "%s has an entry" % id)
			continue
		var d: DecorationDef = entries[id]
		expect_eq(d.habitat, table[id][0], "%s habitat" % id)
		expect_eq(d.bands, table[id][1], "%s bands" % id)
		expect_eq(d.depth_max, NARROW.get(id, 10000.0), "%s narrowing" % id)
		expect_eq(d.depth_min, 0.0, "%s depth_min" % id)


func test_no_biotic_entry_is_outside_the_table() -> void:
	var table: Dictionary = _expected()
	for id: StringName in _entries():
		var d: DecorationDef = _entries()[id]
		if d.is_biotic():
			expect(table.has(id), "%s has a row in the table" % id)
			for b: StringName in d.bands:
				expect(BANDS.names.has(b), "%s names a known band (%s)" % [id, b])
				expect(table.has(id) and table[id][1].has(b), "%s has a row for band %s" % [id, b])


func test_dim_and_dark_entries_place_in_their_band() -> void:
	for band: StringName in [&"dim", &"dark"]:
		var r: Vector2 = BANDS.range_of(band, DEEPEST_M)
		var mid: float = (r.x + r.y) * 0.5
		for d: DecorationDef in DecorationRegistry.load_dir().entries():
			if not d.is_biotic() or not d.bands.has(band):
				continue
			var biome: StringName = d.biomes[0]
			var landform: StringName = d.landforms[0] if not d.landforms.is_empty() else &""
			if d.habitat == DecorationDef.Habitat.PELAGIC:
				expect(d.fits(biome, landform, d.slope_min, r.y, BANDS, DEEPEST_M), "%s fits over a floor at %s" % [d.id, band])
				var z: float = d.pelagic_depth(r.y, 0.5, BANDS, DEEPEST_M)
				expect(z >= r.x and z <= r.y, "%s pelagic depth %.0f inside %s" % [d.id, z, band])
				expect(d.bands.has(&"sunlit") or not d.fits(biome, landform, d.slope_min, 5.0, BANDS, DEEPEST_M), "%s not over a shallow floor" % d.id)
			else:
				expect(d.fits(biome, landform, d.slope_min, mid, BANDS, DEEPEST_M), "%s fits on a floor at %.0f m" % [d.id, mid])
				expect(d.bands.has(&"sunlit") or not d.fits(biome, landform, d.slope_min, 5.0, BANDS, DEEPEST_M), "%s not on a shallow floor" % d.id)
