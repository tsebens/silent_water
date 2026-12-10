extends TestCase
## BiomeGround (#2333): each biome's layer bias, tint and ripple strength, blended by biome weight per cell, carried by
## the detail tile to the layer weights and to the tile mesh's vertex colour.

const CELL: float = 10.0
const N: int = 41
const SEED: int = 4242


func _preset() -> MapPreset:
	var p: MapPreset = MapPreset.new()
	p.width_m = (N - 1) * CELL
	p.length_m = (N - 1) * CELL
	return p


## Flat, deep sediment everywhere: sand and mud ground.
func _output() -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(N, N, CELL)
	out.sediment = TerrainGrid.create(N, N, CELL)
	for j: int in range(N):
		for i: int in range(N):
			out.height.set_cell(i, j, -150.0)
			out.sediment.set_cell(i, j, 1.5)
	return out


## One biome with all the weight in every cell.
func _one_biome(id: StringName) -> BiomeMap.Result:
	var bm: BiomeMap.Result = BiomeMap.Result.new()
	bm.ids = [id]
	bm.nx = N
	bm.nz = N
	bm.weights.resize(N * N)
	bm.weights.fill(1.0)
	return bm


func _def(id: StringName, bias: Array, ripple: float) -> BiomeDef:
	var d: BiomeDef = BiomeDef.new()
	d.id = id
	d.layer_bias = PackedFloat32Array(bias)
	d.ripple_strength = ripple
	return d


func _tile(out: TerrainOutput) -> TerrainDetailTile.Tile:
	var stations: StationList = StationList.new()
	var ctx: TerrainDetailTile.Context = TerrainDetailTile.prepare(out, stations, _preset(), TerrainRules.new())
	return TerrainDetailTile.build(out, stations, _preset(), TerrainRules.new(), 1, 1, SEED, ctx)


func _layer_sum(t: TerrainDetailTile.Tile, layer: int) -> float:
	var s: float = 0.0
	for k: int in range(t.n * t.n):
		s += t.layers[k * TerrainLayerWeights.COUNT + layer]
	return s


func test_a_biome_def_gives_its_own_values_and_a_missing_one_is_neutral() -> void:
	expect_eq(BiomeGround.of(null, {}), BiomeGround.neutral(), "no def is neutral")
	var v: PackedFloat32Array = BiomeGround.of(_def(&"x", [2.0, 0.5, 1.0, 1.0, 1.0], 1.4), {})
	expect_near(v[BiomeGround.BIAS], 2.0, 0.0001, "mud bias")
	expect_near(v[BiomeGround.BIAS + 1], 0.5, 0.0001, "sand bias")
	expect_near(v[BiomeGround.RIPPLE], 1.0, 0.0001, "ripple is clamped to 1")
	var d: BiomeDef = _def(&"y", [1.0, 1.0, 1.0, 1.0, 1.0], 0.5)
	expect_near(BiomeGround.of(d, {})[BiomeGround.TINT], 1.0, 0.0001, "a biome with no tint colour is neutral")
	var tint: Color = Color.WHITE
	tint.g = 0.5
	expect_near(BiomeGround.of(d, {&"y": tint})[BiomeGround.TINT + 1], 0.5, 0.0001, "the tint colour handed in is used")
	var got: Dictionary = TerrainSite.biome_tints(Palette.main())
	for id: StringName in got:
		expect(got[id] is Color and BiomeGround.tint_swatches().has(id), "%s's tint comes from its swatch" % id)
	expect(TerrainSite.biome_tints(null).is_empty(), "no palette, no tints")


func test_blend_weights_each_biome_by_its_share() -> void:
	var bm: BiomeMap.Result = BiomeMap.Result.new()
	bm.ids = [&"a", &"b"]
	bm.nx = 2
	bm.nz = 1
	# Cell 0: a quarter a, three quarters b. Cell 1: no weight at all.
	bm.weights = PackedFloat32Array([0.25, 0.75, 0.0, 0.0])
	var by_id: Dictionary = {&"a": _def(&"a", [2.0, 1.0, 1.0, 1.0, 1.0], 0.0), &"b": _def(&"b", [1.0, 1.0, 1.0, 1.0, 1.0], 1.0)}
	var g: PackedFloat32Array = BiomeGround.blend(bm, by_id, {})
	expect_eq(g.size(), 2 * BiomeGround.CH)
	expect_near(g[BiomeGround.BIAS], 1.25, 0.0001, "mud bias is the weighted mean")
	expect_near(g[BiomeGround.RIPPLE], 0.75, 0.0001, "ripple is the weighted mean")
	expect_near(g[BiomeGround.CH + BiomeGround.RIPPLE], 1.0, 0.0001, "a cell with no weight is neutral")


func test_from_fields_scale_moves_the_weights() -> void:
	var plain: PackedFloat32Array = TerrainLayerWeights.from_fields(0.0, 0.0, 1.0, 0.0, 1.5)
	var muddy: PackedFloat32Array = TerrainLayerWeights.from_fields(0.0, 0.0, 1.0, 0.0, 1.5, null,
			PackedFloat32Array([3.0, 1.0, 1.0, 1.0, 1.0]))
	expect(muddy[TerrainLayerWeights.MUD] > plain[TerrainLayerWeights.MUD] + 0.1, "a mud bias raises mud")
	var s: float = 0.0
	for v: float in muddy:
		s += v
	expect_near(s, 1.0, 0.0001, "still sums to one")


func test_without_biomes_the_tile_has_no_ground_look() -> void:
	expect(_tile(_output()).ground.is_empty(), "no biome map, no ground look")


func test_the_biome_reaches_the_tile_weights_and_look() -> void:
	var plain: TerrainDetailTile.Tile = _tile(_output())
	var out: TerrainOutput = _output()
	out.biome_map = _one_biome(&"mud_flat")
	var t: TerrainDetailTile.Tile = _tile(out)
	expect_eq(t.ground.size(), t.n * t.n * BiomeGround.LOOK, "four look floats per vertex")
	var def: BiomeDef = BiomeGround.defs()[&"mud_flat"] as BiomeDef
	expect_near(t.ground[3], def.ripple_strength, 0.001, "the vertex carries the biome's ripple strength")
	expect(_layer_sum(t, TerrainLayerWeights.MUD) > _layer_sum(plain, TerrainLayerWeights.MUD) * 1.2,
			"a mud flat has more mud than neutral ground")


func test_tile_mesh_carries_the_look_as_vertex_colour() -> void:
	var out: TerrainOutput = _output()
	out.biome_map = _one_biome(&"mud_flat")
	var t: TerrainDetailTile.Tile = _tile(out)
	var tt: TerrainTile = TerrainTile.new()
	tt.build_sampled(out.height, t.origin, t.n, t.cell_m, null)
	tt.set_detail(t)
	var colors: PackedColorArray = tt.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	expect_eq(colors.size(), t.n * t.n, "a colour per vertex")
	expect_near(colors[7].a, t.ground[7 * BiomeGround.LOOK + 3], 0.01, "alpha is the ripple strength")
	tt.free()


func test_every_biome_has_a_full_ground_definition() -> void:
	var defs: Dictionary = BiomeGround.defs()
	expect(defs.size() >= 5, "the biomes load")
	for id: StringName in defs:
		var d: BiomeDef = defs[id]
		expect_eq(d.layer_bias.size(), TerrainLayerWeights.COUNT, "%s has five layer multipliers" % id)
		for v: float in d.layer_bias:
			expect(v >= 0.0, "%s's bias is not negative" % id)
		expect(d.ground_tint == &"" or Palette.main().has(d.ground_tint), "%s's tint is a palette swatch" % id)
