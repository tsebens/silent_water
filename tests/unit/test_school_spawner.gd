extends TestCase
## SchoolSpawner and the herring_school entry: count cap, roam radius, freed with the tile, deterministic
## placement, and the swim budget (#932: 50 fish in 5 ms).


func _def(count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_school"
	d.biomes = [&"reef"]
	d.creature_count = count
	d.roam_radius = roam
	d.density = 0.5
	return d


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


func _registry(d: SpawnerDef) -> DecorationRegistry:
	var reg: DecorationRegistry = DecorationRegistry.new()
	reg._defs = [d]
	return reg


func test_def_is_a_spawner_kind() -> void:
	expect_eq(_def(5, 10.0).kind, DecorationDef.Kind.SPAWNER)


func test_places_declared_count_within_roam_radius() -> void:
	var d: SpawnerDef = _def(12, 25.0)
	var sp: SchoolSpawner = SchoolSpawner.new()
	sp.setup(d, 5)
	runner.add_child(sp)
	expect_eq(sp.creature_count(), 12)
	expect_eq(sp.school.fish.size(), 12, "fish exist once in the tree")
	var worst: float = 0.0
	for k: int in range(600):
		sp.school.step_once()
		for p: Vector3 in sp.school.state.positions:
			worst = maxf(worst, p.length())
	expect(worst <= d.roam_radius, "fish stayed within %f of %f" % [worst, d.roam_radius])
	var zero: SchoolSpawner = SchoolSpawner.new()
	zero.setup(_def(0, 25.0), 5)
	runner.add_child(zero)
	expect_eq(zero.creature_count(), 0)
	sp.queue_free()
	zero.queue_free()


func test_herring_school_def_exists() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: SpawnerDef = null
	for e: DecorationDef in reg.entries():
		if e.id == &"herring_school":
			found = e as SpawnerDef
	expect(found != null, "herring_school is a SpawnerDef")
	if found == null:
		return
	expect(found.biomes.has(&"reef") and found.biomes.has(&"mud_flat"))
	expect(found.creature_count <= 50)


func _site(d: SpawnerDef) -> TerrainSite:
	var s: TerrainSite = TerrainSite.new()
	s.build(_output(), 16)
	s.decoration_registry = _registry(d)
	return s


func _focus_at(s: TerrainSite, x: float, z: float) -> void:
	var f: Array[Vector3] = [Vector3(x, -40.0, z)]
	s.update_focus(Vector3(x, -40.0, z), f)
	s.finish_decoration()


func _spawner_total(s: TerrainSite) -> Array[int]:
	var spawners: int = 0
	var fish: int = 0
	for t: TerrainTile in s.tiles:
		var dt: DecoratorTile = s.decoration_of(t)
		if dt == null:
			continue
		spawners += dt.spawners.size()
		for sp: SchoolSpawner in dt.spawners:
			fish += sp.creature_count()
	return [spawners, fish]


func test_tile_clear_frees_spawner_and_creatures() -> void:
	var s: TerrainSite = _site(_def(6, 15.0))
	var c: Vector2 = s.output.height.cell_to_world(8, 8)
	_focus_at(s, c.x, c.y)
	var tot: Array[int] = _spawner_total(s)
	expect(tot[0] > 0, "spawners placed")
	expect_eq(tot[1], tot[0] * 6)
	var held: Array[SchoolSpawner] = []
	for t: TerrainTile in s.tiles:
		var dt: DecoratorTile = s.decoration_of(t)
		if dt != null:
			held.append_array(dt.spawners)
	var far: Vector2 = s.output.height.cell_to_world(60, 60)
	_focus_at(s, far.x, far.y)
	var gone: int = 0
	for sp: SchoolSpawner in held:
		if not is_instance_valid(sp):
			gone += 1
	expect(gone > 0, "spawners of cleared tiles are freed")
	s.free()


func test_placement_deterministic_for_seed() -> void:
	var a: TerrainSite = _site(_def(6, 15.0))
	var b: TerrainSite = _site(_def(6, 15.0))
	var c: Vector2 = a.output.height.cell_to_world(8, 8)
	_focus_at(a, c.x, c.y)
	_focus_at(b, c.x, c.y)
	var pa: Array[Vector3] = []
	var pb: Array[Vector3] = []
	for t: TerrainTile in a.tiles:
		var dt: DecoratorTile = a.decoration_of(t)
		if dt != null:
			for sp: SchoolSpawner in dt.spawners:
				pa.append(sp.position)
	for t: TerrainTile in b.tiles:
		var dt: DecoratorTile = b.decoration_of(t)
		if dt != null:
			for sp: SchoolSpawner in dt.spawners:
				pb.append(sp.position)
	expect(pa.size() > 0)
	expect_eq(pa, pb)
	a.free()
	b.free()


func test_default_def_total_within_swim_budget() -> void:
	var sp: SchoolSpawner = SchoolSpawner.new()
	var d: SpawnerDef = load("res://assets/decorations/herring_school.tres") as SpawnerDef
	expect(d != null)
	if d == null:
		sp.free()
		return
	sp.setup(d, 1)
	runner.add_child(sp)
	expect(sp.creature_count() <= 50, "one spawner is within 50 fish")
	var t0: int = Time.get_ticks_usec()
	for i: int in range(30):
		sp.school.step_once()
	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0 / 30.0
	expect(ms < 5.0, "step %f ms (< 5)" % ms)
	sp.queue_free()
