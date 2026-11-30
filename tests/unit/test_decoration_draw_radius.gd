extends TestCase
## Per-entry draw radius (#1650): far tiles hold only the large-radius entries, near tiles both; tiles stream out and back
## to the same placements.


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


func _def(id: StringName, radius: float) -> DecorationDef:
	var d: DecorationDef = DecorationDef.new()
	d.id = id
	d.biomes = [&"reef"]
	d.density = 2.0
	d.draw_radius = radius
	d.scene = _scene()
	return d


func _site() -> TerrainSite:
	var s: TerrainSite = TerrainSite.new()
	s.build(_output(), 16)
	s.decoration_radius = 100.0
	var reg: DecorationRegistry = DecorationRegistry.new()
	reg._defs = [_def(&"big", 400.0), _def(&"small", 0.0)]
	s.decoration_registry = reg
	return s


func _focus_at(s: TerrainSite, x: float, z: float) -> void:
	var f: Array[Vector3] = [Vector3(x, -40.0, z)]
	s.update_focus(Vector3(x, -40.0, z), f)
	s.finish_decoration()


func _names(d: DecoratorTile) -> Array[String]:
	var n: Array[String] = []
	for b: MultiMeshInstance3D in d.batches:
		n.append(b.name.get_slice("_", 1))
	n.sort()
	return n


func _signature(d: DecoratorTile) -> Array:
	var sig: Array = []
	for b: MultiMeshInstance3D in d.batches:
		for i: int in range(b.multimesh.instance_count):
			sig.append(b.multimesh.get_instance_transform(i))
	return sig


func test_far_tile_gets_only_the_large_entry() -> void:
	var s: TerrainSite = _site()
	var c: Vector2 = s.output.height.cell_to_world(0, 0)
	_focus_at(s, c.x, c.y)
	var near_seen: bool = false
	var far_seen: bool = false
	for t: TerrainTile in s.tiles:
		var d: DecoratorTile = s.decoration_of(t)
		var dist: float = t.distance_to(c.x, c.y)
		if dist <= 100.0:
			expect(d != null and _names(d) == ["big", "small"])
			near_seen = true
		elif dist <= 400.0 and d != null and not d.batches.is_empty():
			expect_eq(_names(d), ["big"])
			far_seen = true
	expect(near_seen)
	expect(far_seen)
	s.free()


func test_leaving_range_frees_and_reentering_rebuilds_same_placements() -> void:
	var s: TerrainSite = _site()
	var c: Vector2 = s.output.height.cell_to_world(0, 0)
	_focus_at(s, c.x, c.y)
	var target: TerrainTile = null
	for t: TerrainTile in s.tiles:
		if t.distance_to(c.x, c.y) <= 100.0 and s.decoration_of(t) != null and s.decoration_of(t).batches.size() == 2:
			target = t
			break
	expect(target != null)
	var before: Array = _signature(s.decoration_of(target))
	var e: Vector2 = s.output.height.cell_to_world(64, 64)
	_focus_at(s, e.x + 5000.0, e.y + 5000.0)
	expect(s.decoration_of(target) == null)
	_focus_at(s, c.x, c.y)
	expect_eq(_signature(s.decoration_of(target)), before)
	s.free()


func test_tile_moving_far_to_near_gains_near_entries() -> void:
	var s: TerrainSite = _site()
	var c: Vector2 = s.output.height.cell_to_world(0, 0)
	var e: Vector2 = s.output.height.cell_to_world(64, 64)
	_focus_at(s, e.x, e.y)
	var target: TerrainTile = null
	for t: TerrainTile in s.tiles:
		var dd: float = t.distance_to(e.x, e.y)
		if dd > 150.0 and dd < 350.0 and t.distance_to(c.x, c.y) <= 100.0:
			target = t
	if target == null:
		for t: TerrainTile in s.tiles:
			if t.distance_to(e.x, e.y) > 150.0 and t.distance_to(e.x, e.y) < 350.0:
				target = t
				break
	expect(target != null)
	var focus: Vector2 = Vector2(target.rect.get_center())
	_focus_at(s, e.x, e.y)
	var far_d: DecoratorTile = s.decoration_of(target)
	if far_d != null:
		expect(not _names(far_d).has("small"))
	_focus_at(s, focus.x, focus.y)
	expect_eq(_names(s.decoration_of(target)), ["big", "small"])
	s.free()
