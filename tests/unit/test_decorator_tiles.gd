extends TestCase
## DecoratorTile and TerrainSite decoration: one batch per prop per tile, collision only for colliding entries,
## clearing outside the radius, height_at unchanged.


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


func _def(id: StringName, collides: bool) -> DecorationDef:
	var d: DecorationDef = DecorationDef.new()
	d.id = id
	d.biomes = [&"reef"]
	d.density = 2.0
	d.collides = collides
	d.scene = _scene()
	return d


func _registry() -> DecorationRegistry:
	var reg: DecorationRegistry = DecorationRegistry.new()
	reg._defs = [_def(&"rock", true), _def(&"weed", false)]
	return reg


func _site() -> TerrainSite:
	var s: TerrainSite = TerrainSite.new()
	s.build(_output(), 16)
	s.decoration_registry = _registry()
	return s


func _focus_at(s: TerrainSite, x: float, z: float) -> void:
	var f: Array[Vector3] = [Vector3(x, -40.0, z)]
	s.update_focus(Vector3(x, -40.0, z), f)
	s.finish_decoration()


func test_one_batch_per_prop_and_collision_only_when_marked() -> void:
	var s: TerrainSite = _site()
	var c: Vector2 = s.output.height.cell_to_world(8, 8)
	_focus_at(s, c.x, c.y)
	expect(s.decorated_tile_count() > 0)
	for t: TerrainTile in s.tiles:
		var d: DecoratorTile = s.decoration_of(t)
		if d == null:
			continue
		expect_eq(d.batches.size(), 2)
		expect(d.body != null)
		var rocks: int = 0
		for b: MultiMeshInstance3D in d.batches:
			if b.name.begins_with("Batch_rock"):
				rocks = b.multimesh.instance_count
		expect_eq(d.body.get_child_count(), rocks)
	s.free()


func test_no_collision_without_colliding_entries() -> void:
	var s: TerrainSite = _site()
	s.decoration_registry._defs = [_def(&"weed", false)]
	var c: Vector2 = s.output.height.cell_to_world(8, 8)
	_focus_at(s, c.x, c.y)
	for t: TerrainTile in s.tiles:
		var d: DecoratorTile = s.decoration_of(t)
		if d != null:
			expect(d.body == null)
			expect_eq(d.batches.size(), 1)
	s.free()


func test_tiles_outside_radius_cleared() -> void:
	var s: TerrainSite = _site()
	var a: Vector2 = s.output.height.cell_to_world(8, 8)
	_focus_at(s, a.x, a.y)
	var before: int = s.decorated_tile_count()
	expect(before > 0)
	var far: Vector2 = s.output.height.cell_to_world(60, 60)
	_focus_at(s, far.x, far.y)
	for t: TerrainTile in s.tiles:
		if t.distance_to(far.x, far.y) > s.decoration_radius:
			expect(s.decoration_of(t) == null)
	expect(s.decorated_tile_count() > 0)
	s.free()


func test_height_at_unchanged() -> void:
	var s: TerrainSite = _site()
	var c: Vector2 = s.output.height.cell_to_world(8, 8)
	var h: float = s.height_at(c.x + 3.0, c.y + 4.0)
	_focus_at(s, c.x, c.y)
	expect_near(s.height_at(c.x + 3.0, c.y + 4.0), h, 0.0001)
	s.free()


func test_decoration_off_with_zero_radius() -> void:
	var s: TerrainSite = _site()
	s.decoration_radius = 0.0
	var c: Vector2 = s.output.height.cell_to_world(8, 8)
	_focus_at(s, c.x, c.y)
	expect_eq(s.decorated_tile_count(), 0)
	s.free()


func test_variants_batch_per_scene_and_are_deterministic() -> void:
	var def: DecorationDef = _def(&"rock", true)
	def.variants = [_scene(), _scene()]
	def.density = 3.0
	var reg: DecorationRegistry = DecorationRegistry.new()
	reg._defs = [def]
	var out: TerrainOutput = _output()
	var rect: Rect2 = Rect2(Vector2(-100.0, -100.0), Vector2(200.0, 200.0))
	var a: Array[Decorator.Placed] = Decorator.place(out, reg, rect)
	var b: Array[Decorator.Placed] = Decorator.place(out, reg, rect)
	expect(a.size() > 10, "enough placed")
	var seen: Dictionary = {}
	for i: int in range(a.size()):
		expect_eq(a[i].variant, b[i].variant, "same pick on repeat")
		expect(a[i].variant >= 0 and a[i].variant < 3, "pick in range")
		seen[a[i].variant] = true
	expect_eq(seen.size(), 3, "all three scenes get picked")
	var tile: DecoratorTile = DecoratorTile.new()
	tile.build(a, {})
	expect_eq(tile.batches.size(), 3, "one batch per variant")
	var total: int = 0
	for mm: MultiMeshInstance3D in tile.batches:
		total += mm.multimesh.instance_count
	expect_eq(total, a.size())
	tile.free()


func test_no_creatures_switch_places_no_spawners() -> void:
	var d: SpawnerDef = load("res://assets/decorations/octopus.tres") as SpawnerDef
	var p: Decorator.Placed = Decorator.Placed.new()
	p.def = d
	p.transform = Transform3D(Basis.IDENTITY, Vector3(10.0, -5.0, 20.0))
	var placed: Array[Decorator.Placed] = [p]
	DevSettings.no_creatures = true
	var off: DecoratorTile = DecoratorTile.new()
	off.build(placed, {})
	DevSettings.no_creatures = false
	var on: DecoratorTile = DecoratorTile.new()
	on.build(placed, {})
	expect_eq(off.spawners.size(), 0)
	expect_eq(on.spawners.size(), 1)
	off.free()
	on.free()
