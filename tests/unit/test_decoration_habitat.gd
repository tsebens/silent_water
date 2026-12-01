extends TestCase
## DecorationDef habitat and bands: benthic and demersal read the seabed depth, pelagic is placed inside its band over
## a deep enough floor, and entries with no habitat place as before.

const BANDS: DepthBands = preload("res://assets/biota/depth_bands.tres")
const RECT: Rect2 = Rect2(-100, -100, 128, 128)


func _output(depth: float) -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.seed_value = 77
	out.height = TerrainGrid.create(41, 41, 10.0, -depth)
	var bm: BiomeMap.Result = BiomeMap.Result.new()
	bm.nx = 41
	bm.nz = 41
	bm.ids = [&"reef", &"other"]
	bm.weights.resize(41 * 41 * 2)
	for c: int in range(41 * 41):
		bm.weights[c * 2] = 1.0
	out.biome_map = bm
	return out


func _def(habitat: DecorationDef.Habitat, bands: Array[StringName]) -> DecorationDef:
	var d: DecorationDef = DecorationDef.new()
	d.id = &"critter"
	d.kind = DecorationDef.Kind.BIOTIC_PROP
	d.biomes = [&"reef"]
	d.density = 2.0
	d.habitat = habitat
	d.bands = bands
	return d


func _place(def: DecorationDef, depth: float) -> Array[Decorator.Placed]:
	var reg: DecorationRegistry = DecorationRegistry.new()
	reg._defs = [def]
	return Decorator.place(_output(depth), reg, RECT)


func test_benthic_band_is_seabed_depth() -> void:
	var d: DecorationDef = _def(DecorationDef.Habitat.BENTHIC, [&"twilight"])
	expect(d.fits(&"reef", &"", 0.0, 50.0, BANDS, 400.0))
	expect(not d.fits(&"reef", &"", 0.0, 20.0, BANDS, 400.0))
	expect(not d.fits(&"reef", &"", 0.0, 150.0, BANDS, 400.0))
	expect(_place(d, 50.0).size() > 0)
	expect_eq(_place(d, 150.0).size(), 0)


func test_depth_range_narrows_inside_band() -> void:
	var d: DecorationDef = _def(DecorationDef.Habitat.BENTHIC, [&"twilight"])
	d.depth_min = 60.0
	expect(not d.fits(&"reef", &"", 0.0, 40.0, BANDS, 400.0))
	expect(d.fits(&"reef", &"", 0.0, 70.0, BANDS, 400.0))


func test_pelagic_inside_band_over_deep_floor_only() -> void:
	var d: DecorationDef = _def(DecorationDef.Habitat.PELAGIC, [&"twilight"])
	var deep: Array[Decorator.Placed] = _place(d, 80.0)
	expect(deep.size() > 0)
	for p: Decorator.Placed in deep:
		expect(p.keep_y)
		expect(-p.transform.origin.y >= 30.0 and -p.transform.origin.y <= 80.0, "inside band and above floor")
	expect_eq(_place(d, 20.0).size(), 0)
	var wide: Array[Decorator.Placed] = _place(d, 500.0)
	for p: Decorator.Placed in wide:
		expect(-p.transform.origin.y >= 30.0 and -p.transform.origin.y <= 100.0, "inside band, not floor")


func test_demersal_within_five_m_of_floor_and_deterministic() -> void:
	var d: DecorationDef = _def(DecorationDef.Habitat.DEMERSAL, [&"twilight"])
	var a: Array[Decorator.Placed] = _place(d, 60.0)
	var b: Array[Decorator.Placed] = _place(d, 60.0)
	expect(a.size() > 0)
	expect_eq(a.size(), b.size())
	for i: int in range(a.size()):
		expect(a[i].transform.origin.is_equal_approx(b[i].transform.origin))
		expect(a[i].lift >= 0.0 and a[i].lift <= 5.0)
		expect(a[i].transform.origin.y - (-60.0) <= 5.0 + 0.001)
		expect(not a[i].keep_y)


func test_no_habitat_places_as_before() -> void:
	var d: DecorationDef = _def(DecorationDef.Habitat.BENTHIC, [])
	d.depth_min = 10.0
	d.depth_max = 100.0
	# The old rule: the metre range alone.
	for depth: float in [5.0, 10.0, 50.0, 100.0, 120.0]:
		expect_eq(d.fits(&"reef", &"", 0.0, depth, BANDS, 400.0), depth >= 10.0 and depth <= 100.0)
		expect_eq(d.fits(&"reef", &"", 0.0, depth), depth >= 10.0 and depth <= 100.0)
	var placed: Array[Decorator.Placed] = _place(d, 50.0)
	expect(placed.size() > 0)
	for p: Decorator.Placed in placed:
		expect_near(p.transform.origin.y, -50.0, 0.001)
		expect(not p.keep_y and p.lift == 0.0)


func test_moon_jelly_placed_over_200_m_floor() -> void:
	var d: DecorationDef = (load("res://assets/decorations/moon_jelly.tres") as DecorationDef).duplicate() as DecorationDef
	d.habitat = DecorationDef.Habitat.PELAGIC
	d.bands = [&"sunlit"]
	d.depth_min = 0.0
	d.depth_max = 10000.0
	d.density = 0.05
	d.biomes = [&"reef"]
	var placed: Array[Decorator.Placed] = _place(d, 200.0)
	expect(placed.size() > 0)
	for p: Decorator.Placed in placed:
		expect(-p.transform.origin.y >= 0.0 and -p.transform.origin.y <= 30.0)
