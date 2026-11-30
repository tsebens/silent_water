extends TestCase
## Vent placement (#1306): one active cluster per vent point and nowhere else; dead chimneys and mounds scatter only in
## the vent field on footslope and flat ground; identical for the same seed.

const VENTS: Array[Vector3] = [Vector3(-120.0, 35.0, -80.0), Vector3(40.0, -60.0, -75.0), Vector3(300.0, 300.0, -70.0)]


func _output(biome: StringName = &"vent_field") -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.seed_value = 777
	out.height = TerrainGrid.create(81, 81, 10.0, -80.0)
	out.vents = VENTS.duplicate()
	var bm: BiomeMap.Result = BiomeMap.Result.new()
	bm.nx = 81
	bm.nz = 81
	bm.ids = [biome, &"other"]
	bm.weights.resize(81 * 81 * 2)
	for c: int in range(81 * 81):
		bm.weights[c * 2] = 1.0
	out.biome_map = bm
	out.landform_classes.resize(81 * 81)
	return out


func _keys(list: Array[Decorator.Placed]) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for p: Decorator.Placed in list:
		out.append("%s %s" % [p.def.id, p.transform])
	out.sort()
	return out


func _active(list: Array[Decorator.Placed]) -> Array[Decorator.Placed]:
	var a: Array[Decorator.Placed] = []
	for p: Decorator.Placed in list:
		if p.def.id == VentPlacer.ACTIVE_ID:
			a.append(p)
	return a


func test_one_active_cluster_per_vent() -> void:
	var out: TerrainOutput = _output()
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var active: Array[Decorator.Placed] = _active(Decorator.place(out, reg, Rect2(-400, -400, 800, 800)))
	expect_eq(active.size(), VENTS.size())
	for v: Vector3 in VENTS:
		var n: int = 0
		for p: Decorator.Placed in active:
			var o: Vector3 = p.transform.origin
			if absf(o.x - v.x) < 0.01 and absf(o.z - v.y) < 0.01:
				n += 1
				expect(absf(o.y - v.z) < 1.0, "sits at the vent's height")
		expect_eq(n, 1, "one active cluster at %s" % v)


func test_active_only_at_vents_and_not_scattered() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var tpl: DecorationDef = VentPlacer.template(reg)
	expect(tpl != null, "vent_active registered")
	expect(tpl.biomes.is_empty(), "the active entry has no biome to scatter in")
	var out: TerrainOutput = _output()
	out.vents = []
	expect(_active(Decorator.place(out, reg, Rect2(-400, -400, 800, 800))).is_empty(), "no vents, no active chimney")


func test_tiles_place_each_vent_once() -> void:
	var out: TerrainOutput = _output()
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var n: int = 0
	for r: Rect2 in [Rect2(-400, -400, 400, 800), Rect2(0, -400, 400, 800)]:
		n += _active(Decorator.place(out, reg, r)).size()
	expect_eq(n, VENTS.size())


func test_scatter_only_in_vent_field_on_permitted_landforms() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	for id: StringName in [&"vent_dead_chimney", &"vent_mound"]:
		var d: DecorationDef = null
		for e: DecorationDef in reg.entries():
			if e.id == id:
				d = e
		expect(d != null, "%s registered" % id)
		expect_eq(d.kind, DecorationDef.Kind.ABIOTIC_PROP)
		expect(d.collides, "%s collides" % id)
		expect(d.density > 0.0)
		expect(d.fits(&"vent_field", &"footslope", 10.0, 200.0))
		expect(d.fits(&"vent_field", &"flat", 2.0, 200.0))
		expect(not d.fits(&"vent_field", &"peak", 2.0, 200.0))
		expect(not d.fits(&"vent_field", &"ridge", 2.0, 200.0))
		expect(not d.fits(&"hard_ground", &"flat", 2.0, 200.0))
		expect(not d.fits(&"sediment_plain", &"footslope", 2.0, 200.0))
	var rect: Rect2 = Rect2(-300, -300, 600, 600)
	var out: TerrainOutput = _output()
	var seen: Dictionary = {}
	for p: Decorator.Placed in Decorator.place(out, reg, rect):
		seen[p.def.id] = true
	expect(seen.has(&"vent_dead_chimney") and seen.has(&"vent_mound"), "both scatter in a vent field")
	var other: TerrainOutput = _output(&"sediment_plain")
	other.vents = []
	for p: Decorator.Placed in Decorator.place(other, reg, rect):
		expect(p.def.id != &"vent_dead_chimney" and p.def.id != &"vent_mound", "none outside the vent field")


func test_same_seed_identical() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var rect: Rect2 = Rect2(-300, -300, 600, 600)
	expect_eq(_keys(Decorator.place(_output(), reg, rect)), _keys(Decorator.place(_output(), reg, rect)))
	var o: TerrainOutput = _output()
	o.seed_value = 5
	expect(_keys(Decorator.place(o, reg, rect)) != _keys(Decorator.place(_output(), reg, rect)))
