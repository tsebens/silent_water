extends TestCase
## TerrainLayerWeights: normalisation, the pack/unpack round trip, what the detail tile puts in each layer, the
## biome bias and determinism.

const CELL: float = 10.0
const N: int = 41
const SEED: int = 4242


func _preset() -> MapPreset:
	var p: MapPreset = MapPreset.new()
	p.width_m = (N - 1) * CELL
	p.length_m = (N - 1) * CELL
	return p


## A shelf with a steep scarp across z in -40..40; sediment deep on the north shelf only.
func _output() -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(N, N, CELL)
	out.sediment = TerrainGrid.create(N, N, CELL)
	for j: int in range(N):
		for i: int in range(N):
			var z: float = out.height.z_of(j)
			out.height.set_cell(i, j, -200.0 + 90.0 * smoothstep(-40.0, 40.0, z))
			out.sediment.set_cell(i, j, 0.0 if absf(z) < 60.0 else 4.0)
	return out


func _empty() -> StationList:
	var l: StationList = StationList.new()
	return l


func _tile(bias: TerrainLayerWeights.Bias = null, seed_value: int = SEED) -> TerrainDetailTile.Tile:
	var out: TerrainOutput = _output()
	var ctx: TerrainDetailTile.Context = TerrainDetailTile.prepare(out, _empty(), _preset(), TerrainRules.new(), bias)
	return TerrainDetailTile.build(out, _empty(), _preset(), TerrainRules.new(), 1, 1, seed_value, ctx)


func _argmax(w: PackedFloat32Array) -> int:
	var best: int = 0
	for i: int in range(TerrainLayerWeights.COUNT):
		if w[i] > w[best]:
			best = i
	return best


func _sum(w: PackedFloat32Array) -> float:
	var s: float = 0.0
	for v: float in w:
		s += v
	return s


func test_pack_round_trips_within_quantisation_and_sums_to_one() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	for _t: int in range(200):
		var raw: PackedFloat32Array = PackedFloat32Array()
		for _i: int in range(TerrainLayerWeights.COUNT):
			raw.append(rng.randf() if rng.randf() > 0.3 else 0.0)
		var w: PackedFloat32Array = TerrainLayerWeights.normalise(raw)
		var back: PackedFloat32Array = TerrainLayerWeights.unpack(TerrainLayerWeights.pack(w))
		expect(absf(_sum(back) - 1.0) < 1.0e-5, "unpacked weights sum to 1")
		for i: int in range(TerrainLayerWeights.COUNT):
			expect(absf(back[i] - w[i]) <= 3.0 / 255.0, "weight %d is within quantisation error" % i)


func test_pack_all_matches_pack_per_vertex() -> void:
	var a: PackedFloat32Array = TerrainLayerWeights.from_fields(1.0, 0.0, 0.0, 1.0, 0.0)
	var b: PackedFloat32Array = TerrainLayerWeights.from_fields(0.0, 0.0, 1.0, 0.0, 4.0)
	var both: PackedFloat32Array = a + b
	var bytes: PackedByteArray = TerrainLayerWeights.pack_all(both, 2)
	expect_eq(TerrainLayerWeights.unpack(bytes, 0), TerrainLayerWeights.unpack(TerrainLayerWeights.pack(a)), "first vertex")
	expect_eq(TerrainLayerWeights.unpack(bytes, 1), TerrainLayerWeights.unpack(TerrainLayerWeights.pack(b)), "second vertex")


func test_each_kind_of_ground_has_its_own_dominant_layer() -> void:
	expect_eq(_argmax(TerrainLayerWeights.from_fields(1.0, 0.0, 0.0, 1.0, 0.0)), TerrainLayerWeights.CLIFF, "steep rock is cliff rock")
	expect_eq(_argmax(TerrainLayerWeights.from_fields(0.4, 0.0, 0.0, 0.0, 0.0)), TerrainLayerWeights.ROCK, "gentler rock is rock")
	expect_eq(_argmax(TerrainLayerWeights.from_fields(0.0, 0.9, 0.05, 0.0, 0.0)), TerrainLayerWeights.GRAVEL, "scree is gravel")
	expect_eq(_argmax(TerrainLayerWeights.from_fields(0.0, 0.0, 1.0, 0.0, 0.0)), TerrainLayerWeights.SAND, "thin flat sediment is sand")
	expect_eq(_argmax(TerrainLayerWeights.from_fields(0.0, 0.0, 1.0, 0.0, 4.0)), TerrainLayerWeights.MUD, "deep flat sediment is mud")


func test_the_detail_tile_puts_cliff_on_the_scarp_and_soft_layers_on_the_shelf() -> void:
	var t: TerrainDetailTile.Tile = _tile()
	var steepest: int = 0
	var best: float = -1.0
	for j: int in range(1, t.n - 1):
		for i: int in range(1, t.n - 1):
			var gx: float = (t.get_height(i + 1, j) - t.get_height(i - 1, j)) / (2.0 * t.cell_m)
			var gz: float = (t.get_height(i, j + 1) - t.get_height(i, j - 1)) / (2.0 * t.cell_m)
			var g: float = sqrt(gx * gx + gz * gz)
			if g > best:
				best = g
				steepest = j * t.n + i
	expect_eq(_argmax(t.layers.slice(steepest * 5, steepest * 5 + 5)), TerrainLayerWeights.CLIFF, "the steepest cell is cliff rock")
	# Tile row 1 spans z -72..56, so row 0 of the tile (z = -72) is the sediment-free shelf edge; look at flat cells.
	var soft: int = 0
	var flat: int = 0
	for k: int in range(t.n * t.n):
		var d: int = _argmax(t.layers.slice(k * 5, k * 5 + 5))
		if t.rock[k] < 0.01:
			flat += 1
			if d == TerrainLayerWeights.MUD or d == TerrainLayerWeights.SAND:
				soft += 1
	expect(flat > 100, "the tile has flat ground")
	expect(soft > 0.9 * flat, "flat sediment cells are mud or sand")
	for k: int in range(t.n * t.n):
		expect(absf(_sum(t.layers.slice(k * 5, k * 5 + 5)) - 1.0) < 1.0e-4, "weights sum to 1")
		if k > 50:
			break


func test_a_biome_changes_the_mix() -> void:
	var neutral: TerrainDetailTile.Tile = _tile()
	var bias: TerrainLayerWeights.Bias = TerrainLayerWeights.Bias.new()
	bias.rock = 0.0
	bias.cliff = 0.0
	bias.gravel = 4.0
	var biased: TerrainDetailTile.Tile = _tile(bias)
	var diff: float = 0.0
	for k: int in range(neutral.layers.size()):
		diff = maxf(diff, absf(neutral.layers[k] - biased.layers[k]))
	expect(diff > 0.2, "a biome moves the layer weights")
	var rock_sum: float = 0.0
	for k: int in range(biased.n * biased.n):
		rock_sum += biased.layers[k * 5 + TerrainLayerWeights.ROCK] + biased.layers[k * 5 + TerrainLayerWeights.CLIFF]
	expect_eq(rock_sum, 0.0, "a zero rock bias removes rock")


func test_same_seed_same_weights() -> void:
	expect_eq(_tile().layers, _tile().layers, "identical twice")


func test_tile_meshes_carry_the_packed_weights() -> void:
	var t: TerrainDetailTile.Tile = _tile()
	var tt: TerrainTile = TerrainTile.new()
	tt.build_sampled(_output().height, t.origin, t.n, t.cell_m, null)
	tt.set_detail(t)
	var arrays: Array = tt.mesh.surface_get_arrays(0)
	var bytes: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
	expect_eq(bytes.size(), t.n * t.n * TerrainLayerWeights.PACKED_BYTES, "four bytes per vertex")
	var k: int = 100
	var want: PackedFloat32Array = t.layers.slice(k * 5, k * 5 + 5)
	var got: PackedFloat32Array = TerrainLayerWeights.unpack(bytes, k)
	for i: int in range(5):
		expect(absf(want[i] - got[i]) <= 3.0 / 255.0, "mesh weight %d matches the tile" % i)
	tt.free()
