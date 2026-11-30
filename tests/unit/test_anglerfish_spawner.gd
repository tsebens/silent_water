extends TestCase
## AnglerfishSpawner: count, roam radius, determinism for a seed, freed with its tile, and the entry's habitat, band and
## placement on the default seed.

const BANDS: DepthBands = preload("res://assets/biota/depth_bands.tres")


func _def(count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_anglerfish"
	d.biomes = [&"mud_flat"]
	d.creature_count = count
	d.roam_radius = roam
	return d


func test_places_declared_count_within_roam_radius() -> void:
	var d: SpawnerDef = _def(3, 4.0)
	var sp: AnglerfishSpawner = AnglerfishSpawner.new()
	sp.setup(d, 5)
	runner.add_child(sp)
	expect_eq(sp.creature_count(), 3)
	expect_eq(sp.get_child_count(), 3)
	var worst: float = 0.0
	for k: int in range(2000):
		sp.step(1.0)
		for s: AnglerfishSwimmer in sp.fish:
			worst = maxf(worst, s.position.length())
	expect(worst <= d.roam_radius, "anglerfish stayed within %f of %f" % [worst, d.roam_radius])
	expect(worst > 0.0, "they moved")
	sp.queue_free()


func test_zero_count_places_none() -> void:
	var sp: AnglerfishSpawner = AnglerfishSpawner.new()
	sp.setup(_def(0, 4.0), 5)
	runner.add_child(sp)
	expect_eq(sp.creature_count(), 0)
	sp.queue_free()


func test_deterministic_for_seed_and_phases_differ() -> void:
	var a: AnglerfishSpawner = AnglerfishSpawner.new()
	var b: AnglerfishSpawner = AnglerfishSpawner.new()
	var c: AnglerfishSpawner = AnglerfishSpawner.new()
	a.setup(_def(3, 4.0), 11)
	b.setup(_def(3, 4.0), 11)
	c.setup(_def(3, 4.0), 12)
	runner.add_child(a)
	runner.add_child(b)
	runner.add_child(c)
	a.step(30.0)
	b.step(30.0)
	c.step(30.0)
	var same: bool = true
	var differs: bool = false
	for i: int in range(3):
		if not a.fish[i].position.is_equal_approx(b.fish[i].position):
			same = false
		if not a.fish[i].position.is_equal_approx(c.fish[i].position):
			differs = true
	expect(same, "same seed, same positions")
	expect(differs, "different seed, different positions")
	expect(not a.fish[0].position.is_equal_approx(a.fish[1].position), "random phases")
	a.queue_free()
	b.queue_free()
	c.queue_free()


func test_entry_is_demersal_in_the_dark_band() -> void:
	var d: SpawnerDef = load("res://assets/decorations/anglerfish.tres") as SpawnerDef
	expect_eq(d.habitat, DecorationDef.Habitat.DEMERSAL)
	expect_eq(d.bands, [&"dark"] as Array[StringName])
	expect(_registry_has(&"anglerfish"), "loaded by the registry")


func _registry_has(id: StringName) -> bool:
	for def: DecorationDef in DecorationRegistry.load_dir().entries():
		if def.id == id:
			return true
	return false


func test_anglerfish_entry_spawns_via_decorator_tile() -> void:
	var d: SpawnerDef = load("res://assets/decorations/anglerfish.tres") as SpawnerDef
	var tile: DecoratorTile = DecoratorTile.new()
	var p: Decorator.Placed = Decorator.Placed.new()
	p.def = d
	p.transform = Transform3D(Basis.IDENTITY, Vector3(10.0, -5.0, 20.0))
	var placed: Array[Decorator.Placed] = [p]
	tile.build(placed, {})
	expect_eq(tile.spawners.size(), 1)
	if tile.spawners.size() == 1:
		var sp: AnglerfishSpawner = tile.spawners[0] as AnglerfishSpawner
		expect(sp != null, "an AnglerfishSpawner")
		if sp != null:
			expect(sp.creature_count() <= d.creature_count)
			expect_eq(sp.position, Vector3(10.0, -5.0, 20.0))
			var first: Node3D = sp.fish[0]
			tile.free()
			expect(not is_instance_valid(sp), "spawner freed with its tile")
			expect(not is_instance_valid(first), "fish freed with its tile")
			return
	tile.free()


func test_places_on_the_default_seed_in_the_dark_band() -> void:
	var d: DecorationDef = load("res://assets/decorations/anglerfish.tres") as DecorationDef
	var out: TerrainOutput = DiveTerrain.output(DiveTerrain.DEFAULT_SEED)
	expect(out != null, "default seed generates")
	if out == null:
		return
	var reg: DecorationRegistry = DecorationRegistry.new()
	reg._defs = [d]
	var placed: Array[Decorator.Placed] = Decorator.place(out, reg, Rect2(-1500, -1500, 3000, 3000))
	expect(placed.size() > 0, "at least one anglerfish group on the default seed")
	for p: Decorator.Placed in placed:
		var floor_depth: float = -out.height.sample(p.transform.origin.x, p.transform.origin.z)
		expect(BANDS.band_of(floor_depth) == &"dark", "floor under it is in the dark band, %f" % floor_depth)


func test_placement_is_spawner_local_off_origin() -> void:
	var sp: AnglerfishSpawner = AnglerfishSpawner.new()
	sp.position = Vector3(500.0, 0.0, 300.0)
	sp.setup(_def(3, 40.0), 5)
	runner.add_child(sp)
	sp.step(2.0)
	expect_eq(sp.get_child_count(), 3)
	for c: Node in sp.get_children():
		var n: Node3D = c as Node3D
		expect(n.position.length() < 100.0, "creature stays beside its spawner, local %s" % n.position)
	sp.queue_free()
