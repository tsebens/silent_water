extends TestCase
## Decorator and PlacementSampler: determinism, border agreement, fit filtering, density, clustering and budget.


func _output(slope_per_m: float = 0.0, biome_id: StringName = &"reef", depth: float = 50.0) -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.seed_value = 1234
	out.height = TerrainGrid.create(41, 41, 10.0, -depth)
	for j: int in range(41):
		for i: int in range(41):
			out.height.set_cell(i, j, -depth + slope_per_m * out.height.x_of(i))
	var bm: BiomeMap.Result = BiomeMap.Result.new()
	bm.nx = 41
	bm.nz = 41
	bm.ids = [biome_id, &"other"]
	bm.weights.resize(41 * 41 * 2)
	for c: int in range(41 * 41):
		bm.weights[c * 2] = 1.0
	out.biome_map = bm
	return out


func _registry(defs: Array[DecorationDef]) -> DecorationRegistry:
	var reg: DecorationRegistry = DecorationRegistry.new()
	reg._defs = defs
	return reg


func _def(id: StringName, density: float, clustering: float = 0.0) -> DecorationDef:
	var d: DecorationDef = DecorationDef.new()
	d.id = id
	d.biomes = [&"reef"]
	d.density = density
	d.clustering = clustering
	return d


func _keys(list: Array[Decorator.Placed]) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for p: Decorator.Placed in list:
		out.append("%s %s" % [p.def.id, p.transform.origin])
	out.sort()
	return out


func test_same_seed_and_tile_identical() -> void:
	var reg: DecorationRegistry = _registry([_def(&"a", 2.0, 0.5)])
	var rect: Rect2 = Rect2(-100, -100, 128, 128)
	expect_eq(_keys(Decorator.place(_output(), reg, rect)), _keys(Decorator.place(_output(), reg, rect)))


func test_neighbouring_tiles_agree() -> void:
	var reg: DecorationRegistry = _registry([_def(&"a", 2.0, 0.6)])
	var whole: PackedStringArray = _keys(Decorator.place(_output(), reg, Rect2(-100, -100, 200, 100)))
	var halves: Array[Decorator.Placed] = Decorator.place(_output(), reg, Rect2(-100, -100, 87, 100))
	halves.append_array(Decorator.place(_output(), reg, Rect2(-13, -100, 113, 100)))
	expect(whole.size() > 50)
	expect_eq(_keys(halves), whole)


func test_different_seed_differs() -> void:
	var reg: DecorationRegistry = _registry([_def(&"a", 2.0)])
	var o: TerrainOutput = _output()
	o.seed_value = 99
	expect(_keys(Decorator.place(o, reg, Rect2(-100, -100, 100, 100))) != _keys(Decorator.place(_output(), reg, Rect2(-100, -100, 100, 100))))


func test_only_fitting_entries() -> void:
	var wrong_biome: DecorationDef = _def(&"wrong_biome", 5.0)
	wrong_biome.biomes = [&"nowhere"]
	var too_deep: DecorationDef = _def(&"too_deep", 5.0)
	too_deep.kind = DecorationDef.Kind.BIOTIC_PROP
	too_deep.depth_max = 20.0
	var abiotic_deep: DecorationDef = _def(&"abiotic", 5.0)
	abiotic_deep.depth_max = 20.0
	var flat_only: DecorationDef = _def(&"flat_only", 5.0)
	flat_only.slope_max = 10.0
	var fine: DecorationDef = _def(&"fine", 5.0)
	var reg: DecorationRegistry = _registry([wrong_biome, too_deep, abiotic_deep, flat_only, fine])
	var seen: Dictionary = {}
	for p: Decorator.Placed in Decorator.place(_output(), reg, Rect2(-100, -100, 100, 100)):
		seen[p.def.id] = true
	expect(seen.has(&"fine"))
	expect(seen.has(&"abiotic"))
	expect(seen.has(&"flat_only"))
	expect(not seen.has(&"wrong_biome"))
	expect(not seen.has(&"too_deep"))
	# On a 30 degree slope the flat-only entry is gone.
	var steep: Dictionary = {}
	for p: Decorator.Placed in Decorator.place(_output(tan(deg_to_rad(30.0))), reg, Rect2(-100, -100, 100, 100)):
		steep[p.def.id] = true
	expect(not steep.has(&"flat_only"))
	expect(steep.has(&"fine"))


func test_weight_thins_points() -> void:
	var out: TerrainOutput = _output()
	for c: int in range(41 * 41):
		out.biome_map.weights[c * 2] = 0.25
	var reg: DecorationRegistry = _registry([_def(&"a", 4.0)])
	var n: int = Decorator.place(out, reg, Rect2(-200, -200, 400, 400)).size()
	# 160000 m^2 at 4 per 100 m^2 is 6400 candidates, a quarter kept.
	expect(absi(n - 1600) < 200, "kept %d" % n)


func test_density_on_flat_tile() -> void:
	var reg: DecorationRegistry = _registry([_def(&"a", 3.0)])
	var n: int = Decorator.place(_output(), reg, Rect2(-200, -200, 400, 400)).size()
	expect(absi(n - 4800) < 200, "placed %d" % n)


func test_clustered_density_holds_and_points_gather() -> void:
	var rect: Rect2 = Rect2(-200, -200, 400, 400)
	var even: PackedVector3Array = PlacementSampler.points(7, 1, 3.0, 0.0, rect)
	var clumped: PackedVector3Array = PlacementSampler.points(7, 1, 3.0, 1.0, rect)
	expect(absi(clumped.size() - 4800) < 600, "clumped %d" % clumped.size())
	expect(_mean_nearest(clumped) < _mean_nearest(even) * 0.7)


func _mean_nearest(pts: PackedVector3Array) -> float:
	var total: float = 0.0
	var count: int = 0
	for a: int in range(0, pts.size(), 10):
		var best: float = INF
		for b: int in range(pts.size()):
			if a != b:
				best = minf(best, Vector2(pts[a].x, pts[a].y).distance_squared_to(Vector2(pts[b].x, pts[b].y)))
		total += sqrt(best)
		count += 1
	return total / maxf(count, 1)


func test_tile_within_budget() -> void:
	var reg: DecorationRegistry = _registry([_def(&"a", 1.0), _def(&"b", 0.5, 0.5), _def(&"c", 2.0, 0.2)])
	var out: TerrainOutput = _output()
	var t0: int = Time.get_ticks_usec()
	var n: int = Decorator.place(out, reg, Rect2(-64, -64, 128, 128)).size()
	var ms: float = (Time.get_ticks_usec() - t0) / 1000.0
	expect(n > 100)
	expect(ms < 15.0, "tile took %.1f ms" % ms)


func test_burial_sinks_along_up() -> void:
	var plain: DecorationDef = _def(&"a", 2.0)
	var buried: DecorationDef = _def(&"a", 2.0)
	buried.burial_depth = 0.5
	buried.scale_range = Vector2(2.0, 2.0)
	var p: Array[Decorator.Placed] = Decorator.place(_output(), _registry([plain]), Rect2(-50, -50, 50, 50))
	var b: Array[Decorator.Placed] = Decorator.place(_output(), _registry([buried]), Rect2(-50, -50, 50, 50))
	expect(b.size() > 0)
	for q: Decorator.Placed in b:
		# Flat floor at -50 m; scale 2 and depth 0.5 sink it 1 m.
		expect_near(q.transform.origin.y, -51.0, 0.001)
	expect(p.size() > 0)
	expect_near(p[0].transform.origin.y, -50.0, 0.001)


func test_align_to_normal_off_keeps_upright() -> void:
	var slope: float = tan(deg_to_rad(30.0))
	var aligned: DecorationDef = _def(&"a", 2.0)
	var upright: DecorationDef = _def(&"a", 2.0)
	upright.align_to_normal = false
	var a: Array[Decorator.Placed] = Decorator.place(_output(slope), _registry([aligned]), Rect2(-50, -50, 50, 50))
	var u: Array[Decorator.Placed] = Decorator.place(_output(slope), _registry([upright]), Rect2(-50, -50, 50, 50))
	expect(a.size() > 0 and u.size() > 0)
	expect(a[0].transform.basis.y.normalized().dot(Vector3.UP) < 0.9, "aligned leans with the slope")
	for q: Decorator.Placed in u:
		expect_near(q.transform.basis.y.normalized().dot(Vector3.UP), 1.0, 0.0001)
