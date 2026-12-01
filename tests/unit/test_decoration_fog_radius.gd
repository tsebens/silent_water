extends TestCase
## Large life draws out to the fog distance (#1739); small life keeps the site's decoration radius.

const LARGE: Array[StringName] = [
	&"giant_kelp", &"bullwhip_kelp", &"table_coral", &"brain_coral", &"pillar_coral", &"staghorn_coral",
	&"sea_fan", &"shark", &"sea_turtle", &"stingray", &"sailfish",
]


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


func _fog() -> float:
	return TerrainSite.new().fog_distance


func _def(id: StringName, radius: float) -> DecorationDef:
	var d: DecorationDef = DecorationDef.new()
	d.id = id
	d.biomes = [&"reef"]
	d.density = 2.0
	d.draw_radius = radius
	d.scene = _scene()
	return d


func test_large_entries_draw_to_the_fog_distance() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var seen: Array[StringName] = []
	for d: DecorationDef in reg.entries():
		if LARGE.has(d.id):
			seen.append(d.id)
			expect_eq(d.draw_radius, _fog(), "%s draws to the fog distance" % d.id)
		elif not String(d.id).begins_with("rock"):
			expect(d.draw_radius < _fog(), "%s keeps a short draw radius" % d.id)
	for id: StringName in LARGE:
		expect(seen.has(id), "%s registered" % id)


func test_far_tile_holds_only_large_and_near_tile_all() -> void:
	var s: TerrainSite = TerrainSite.new()
	s.build(_output(), 16)
	s.decoration_radius = 100.0
	var reg: DecorationRegistry = DecorationRegistry.new()
	reg._defs = [_def(&"big", _fog()), _def(&"small", 0.0)]
	s.decoration_registry = reg
	var c: Vector2 = s.output.height.cell_to_world(0, 0)
	var f: Array[Vector3] = [Vector3(c.x, -40.0, c.y)]
	s.update_focus(f[0], f)
	s.finish_decoration()
	var near_seen: bool = false
	var far_seen: bool = false
	for t: TerrainTile in s.tiles:
		var d: DecoratorTile = s.decoration_of(t)
		var dist: float = t.distance_to(c.x, c.y)
		var names: Array[String] = []
		if d != null:
			for b: MultiMeshInstance3D in d.batches:
				names.append(b.name.get_slice("_", 1))
		names.sort()
		if dist <= 100.0:
			expect_eq(names, ["big", "small"])
			near_seen = true
		elif dist <= _fog() and not names.is_empty():
			expect_eq(names, ["big"])
			far_seen = true
	expect(near_seen)
	expect(far_seen)
	s.free()
