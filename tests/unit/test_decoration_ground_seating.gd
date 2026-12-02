extends TestCase
## Ground decorations follow the 2 m ground (#1794): built over the macro height they are re-seated when the tile's detail
## arrives; built after it they already match. Batches, collision shapes and spawner nodes all move.

const DETAIL_Y: float = -43.0


func _output() -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.seed_value = 99
	out.height = TerrainGrid.create(65, 65, 10.0, -50.0)
	var bm: BiomeMap.Result = BiomeMap.Result.new()
	bm.nx = 65
	bm.nz = 65
	bm.ids = [&"reef"]
	bm.weights.resize(65 * 65)
	bm.weights.fill(1.0)
	out.biome_map = bm
	out.start = Vector3(out.height.x_of(5), out.height.z_of(5), -50.0)
	return out


func _scene() -> PackedScene:
	var root: Node3D = Node3D.new()
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	mi.name = "M"
	root.add_child(mi)
	mi.owner = root
	var ps: PackedScene = PackedScene.new()
	ps.pack(root)
	root.free()
	return ps


func _site() -> TerrainSite:
	var s: TerrainSite = TerrainSite.new()
	s.build(_output(), 16)
	s.decoration_radius = 100.0
	var d: DecorationDef = DecorationDef.new()
	d.id = &"rock"
	d.biomes = [&"reef"]
	d.density = 2.0
	d.collides = true
	d.scene = _scene()
	var reg: DecorationRegistry = DecorationRegistry.new()
	reg._defs = [d]
	s.decoration_registry = reg
	# One 64 m detail tile, (5, 5), covering x and z 0..64.
	var preset: MapPreset = MapPreset.new()
	preset.width_m = 640.0
	preset.length_m = 640.0
	preset.tile_cells = 32
	preset.detail_cell_m = 2.0
	s._preset = preset
	var t: TerrainTile = TerrainTile.new()
	t.build_sampled(s.output.height, Vector2.ZERO, 33, 2.0, null)
	s.add_child(t)
	s._detail_tiles[Vector2i(5, 5)] = t
	return s


func _apply_detail(s: TerrainSite) -> void:
	var det: TerrainDetailTile.Tile = TerrainDetailTile.Tile.new()
	det.tx = 5
	det.tz = 5
	det.n = 33
	det.cell_m = 2.0
	det.origin = Vector2.ZERO
	det.height.resize(33 * 33)
	det.height.fill(DETAIL_Y)
	det.rock.resize(33 * 33)
	det.sediment.resize(33 * 33)
	s._on_detail_tile(5, 5, det)


func _focus(s: TerrainSite) -> void:
	var f: Array[Vector3] = [Vector3(30.0, -40.0, 30.0)]
	s.update_focus(Vector3(30.0, -40.0, 30.0), f)
	s.finish_decoration()


## Counts how many instances sit in the detail tile; checks every instance of every tile against height_at.
func _check(s: TerrainSite, inside_y: float) -> int:
	var inside: int = 0
	for t: TerrainTile in s.tiles:
		var d: DecoratorTile = s.decoration_of(t)
		if d == null:
			continue
		for bi: int in range(d.batches.size()):
			for xf: Transform3D in d.batch_transforms(bi):
				var o: Vector3 = xf.origin
				expect_near(o.y, s.height_at(o.x, o.z), 0.05)
				if o.x >= 0.0 and o.x <= 64.0 and o.z >= 0.0 and o.z <= 64.0:
					inside += 1
					expect_near(o.y, inside_y, 0.05)
		if d.body != null:
			for c: Node in d.body.get_children():
				var o: Vector3 = (c as CollisionShape3D).transform.origin
				expect_near(o.y, s.height_at(o.x, o.z), 0.05)
	return inside


func test_built_on_macro_then_reseated_on_detail() -> void:
	var s: TerrainSite = _site()
	_focus(s)
	expect_near(s.height_at(10.0, 10.0), -50.0, 0.001)
	var n: int = _check(s, -50.0)
	expect(n > 0, "decorations inside the detail tile")
	_apply_detail(s)
	expect_near(s.height_at(10.0, 10.0), DETAIL_Y, 0.001)
	expect_eq(_check(s, DETAIL_Y), n)
	s.free()


func test_built_after_detail_matches() -> void:
	var s: TerrainSite = _site()
	_apply_detail(s)
	_focus(s)
	expect(_check(s, DETAIL_Y) > 0, "decorations inside the detail tile")
	s.free()
