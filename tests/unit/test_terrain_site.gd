extends TestCase
## TerrainSite: tiles from a macro grid, culling, collision near focus points, queries, determinism.

const CELL: float = 10.0


func _output(nx: int, nz: int, seed_value: int = 1) -> TerrainOutput:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(nx, nz, CELL, -100.0)
	for q: int in range(nx * nz):
		out.height.data[q] = -100.0 - rng.randf() * 50.0
	out.start = Vector3(out.height.x_of(3), out.height.z_of(4), out.height.get_cell(3, 4))
	out.apex_seed = Vector3(out.height.x_of(nx - 4), out.height.z_of(nz - 4), out.height.get_cell(nx - 4, nz - 4))
	out.territory.resize(nx * nz)
	out.territory[(nz - 4) * nx + nx - 4] = 1
	var p: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
	p.id = &"alpha"
	out.placements[&"alpha"] = p
	return out


func _site(out: TerrainOutput) -> TerrainSite:
	var s: TerrainSite = TerrainSite.new()
	s.build(out, 16)
	return s


func test_height_matches_macro_at_cells() -> void:
	var out: TerrainOutput = _output(50, 70)
	var s: TerrainSite = _site(out)
	for ij: Vector2i in [Vector2i(0, 0), Vector2i(10, 20), Vector2i(49, 69), Vector2i(33, 5)]:
		var w: Vector2 = out.height.cell_to_world(ij.x, ij.y)
		expect_near(s.height_at(w.x, w.y), out.height.get_cell(ij.x, ij.y), 0.001)
	s.free()


func test_tiles_cover_grid_and_use_world_material() -> void:
	var out: TerrainOutput = _output(50, 70)
	var s: TerrainSite = _site(out)
	expect_eq(s.tiles.size(), 4 * 5)
	var t: TerrainTile = s.tiles[0]
	expect(t.material_override is WorldRoleMaterial, "terrain on the world role material")
	expect_eq(t.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size(), 17 * 17)
	s.free()


func test_tiles_beyond_range_are_hidden() -> void:
	var out: TerrainOutput = _output(101, 101)
	var s: TerrainSite = _site(out)
	s.fog_distance = 100.0
	s.fog_margin = 20.0
	var corner: Vector3 = Vector3(out.height.x_of(0), 0.0, out.height.z_of(0))
	s.update_focus(corner, [] as Array[Vector3])
	expect(s.visible_tile_count() > 0, "near tiles visible")
	expect(s.visible_tile_count() < s.tiles.size(), "far tiles hidden")
	for t: TerrainTile in s.tiles:
		expect_eq(t.visible, t.distance_to(corner.x, corner.z) <= 120.0)
	var far: TerrainTile = s.tiles[s.tiles.size() - 1]
	expect(not far.visible, "opposite corner hidden")
	s.free()


func test_collision_only_near_focus_points() -> void:
	var out: TerrainOutput = _output(101, 101)
	var s: TerrainSite = _site(out)
	s.collision_range = 50.0
	var focus: Array[Vector3] = [s.start_point()]
	s.update_focus(s.start_point(), focus)
	expect(s.collision_tile_count() >= 1, "collision at the focus")
	expect(s.collision_tile_count() < s.tiles.size(), "not everywhere")
	for t: TerrainTile in s.tiles:
		expect_eq(t.has_collision(), t.distance_to(s.start_point().x, s.start_point().z) <= 50.0)
	var empty: Array[Vector3] = []
	s.update_focus(s.start_point(), empty)
	expect_eq(s.collision_tile_count(), 0)
	s.free()


func test_same_seed_same_heights() -> void:
	var a: TerrainSite = _site(_output(60, 60, 7))
	var b: TerrainSite = _site(_output(60, 60, 7))
	var same: bool = true
	for k: int in range(25):
		var x: float = -280.0 + k * 23.7
		var z: float = -270.0 + k * 21.3
		if a.height_at(x, z) != b.height_at(x, z):
			same = false
	expect(same, "height_at identical over a sample grid")
	a.free()
	b.free()


func test_queries() -> void:
	var out: TerrainOutput = _output(50, 50)
	var s: TerrainSite = _site(out)
	var sp: Vector3 = s.start_point()
	expect_near(sp.x, out.height.x_of(3))
	expect_near(sp.z, out.height.z_of(4))
	expect_near(sp.y, out.height.get_cell(3, 4))
	var ap: Vector3 = s.apex_seed_point()
	expect(s.in_territory(ap.x, ap.z), "apex seed in territory")
	expect(not s.in_territory(sp.x, sp.z), "start outside")
	expect(s.placement(&"alpha") != null)
	expect(s.placement(&"nope") == null)
	s.free()


func test_surface_at_macro_then_finished_tile() -> void:
	var out: TerrainOutput = _output(50, 70)
	out.sediment = TerrainGrid.create(50, 70, CELL, 2.5)
	var s: TerrainSite = _site(out)
	var m: Vector2 = s.surface_at(out.height.x_of(10) + 3.0, out.height.z_of(12) + 4.0)
	expect(m.x >= 0.0 and m.x <= 1.0, "rock weight is 0..1")
	expect_near(m.y, 2.5, 0.0001)
	# A finished tile answers from its own samples, bilinear between vertices.
	var t: TerrainTile = s.tiles[0]
	var det: TerrainDetailTile.Tile = TerrainDetailTile.Tile.new()
	det.n = 3
	det.cell_m = 2.0
	det.origin = Vector2(0.0, 0.0)
	det.height.resize(9)
	det.rock = PackedFloat32Array([0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0])
	det.sediment = PackedFloat32Array([4.0, 0.0, 4.0, 4.0, 0.0, 4.0, 4.0, 0.0, 4.0])
	t.set_detail(det)
	var v: Vector2 = t.sampled_surface(1.0, 1.0)
	expect_near(v.x, 0.5, 0.0001)
	expect_near(v.y, 2.0, 0.0001)
	var e: Vector2 = t.sampled_surface(2.0, 3.0)
	expect_near(e.x, 1.0, 0.0001)
	expect_near(e.y, 0.0, 0.0001)
	s.free()
