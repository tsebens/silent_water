extends TestCase
## TerrainGrid, TerrainNoise and BoxBlur.


func _random_array(nx: int, nz: int, seed_value: int) -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var a: PackedFloat32Array = PackedFloat32Array()
	a.resize(nx * nz)
	for k: int in range(a.size()):
		a[k] = rng.randf_range(-50.0, 50.0)
	return a


func test_blur_matches_naive() -> void:
	for dims: Vector2i in [Vector2i(9, 7), Vector2i(1, 5), Vector2i(6, 1), Vector2i(4, 4)]:
		var src: PackedFloat32Array = _random_array(dims.x, dims.y, 3)
		for r: int in [1, 2, 3, 8]:
			var fast: PackedFloat32Array = BoxBlur.blur(src, dims.x, dims.y, r)
			var slow: PackedFloat32Array = BoxBlur.blur_naive(src, dims.x, dims.y, r)
			var worst: float = 0.0
			for k: int in range(src.size()):
				worst = maxf(worst, absf(fast[k] - slow[k]))
			expect(worst < 0.001, "%s r=%d differs by %f" % [str(dims), r, worst])


func test_blur_edges_and_identity() -> void:
	var src: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 9.0, 0.0, 0.0])
	var out: PackedFloat32Array = BoxBlur.blur(src, 5, 1, 1)
	expect_near(out[0], 0.0)
	expect_near(out[1], 3.0, 0.001)
	expect_near(out[4], 0.0)
	var same: PackedFloat32Array = BoxBlur.blur(src, 5, 1, 0)
	expect_eq(same, src)
	var flat: PackedFloat32Array = PackedFloat32Array()
	flat.resize(25)
	flat.fill(4.0)
	for v: float in BoxBlur.blur(flat, 5, 5, 2):
		expect_near(v, 4.0, 0.001, "a flat field stays flat to the edge")


func test_noise_deterministic_per_seed() -> void:
	var a: TerrainNoise = TerrainNoise.new(5, 400.0, 3)
	var b: TerrainNoise = TerrainNoise.new(5, 400.0, 3)
	var c: TerrainNoise = TerrainNoise.new(6, 400.0, 3)
	var same: bool = true
	var differs: bool = false
	for k: int in range(40):
		var x: float = k * 37.3
		var z: float = k * 11.9 - 100.0
		if a.fbm(x, z) != b.fbm(x, z) or a.ridged(x, z) != b.ridged(x, z):
			same = false
		if a.fbm(x, z) != c.fbm(x, z):
			differs = true
	expect(same, "same seed, same field")
	expect(differs, "another seed, another field")
	expect(absf(a.fbm(123.0, 456.0)) <= 1.05)


func test_grid_index_and_coordinates_round_trip() -> void:
	var g: TerrainGrid = TerrainGrid.for_preset(MapPreset.new())
	expect_eq(g.nx, 171)
	expect_eq(g.nz, 276)
	expect_near(g.x_of(0), -850.0)
	expect_near(g.z_of(g.nz - 1), 1375.0)
	for ij: Vector2i in [Vector2i(0, 0), Vector2i(170, 275), Vector2i(85, 100), Vector2i(3, 200)]:
		var w: Vector2 = g.cell_to_world(ij.x, ij.y)
		expect_eq(g.world_to_cell(w.x, w.y), ij)
		var k: int = g.index(ij.x, ij.y)
		expect_eq(k / g.nx, ij.y)
		expect_eq(k % g.nx, ij.x)
	expect_eq(g.world_to_cell(1e6, -1e6), Vector2i(170, 0))


func test_grid_sample_is_bilinear() -> void:
	var g: TerrainGrid = TerrainGrid.create(3, 3, 10.0)
	for j: int in range(3):
		for i: int in range(3):
			g.set_cell(i, j, i * 10.0 + j * 100.0)
	expect_near(g.sample(0.0, 0.0), 110.0, 0.001)
	expect_near(g.sample(-10.0, -10.0), 0.0, 0.001)
	expect_near(g.sample(5.0, 5.0), 165.0, 0.001)
	expect_near(g.sample(500.0, 500.0), 220.0, 0.001)
