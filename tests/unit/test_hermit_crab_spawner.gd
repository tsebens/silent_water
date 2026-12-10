extends TestCase
## HermitCrabSpawner: declared count cap, roam radius, determinism for a seed, and placement through a terrain tile.


func before_each() -> void:
	# No sub here: a hull pose left by an earlier test would eject the crabs past their roam radius.
	GroundCreatureGuard.clear()


func _def(count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_hermit_crab"
	d.biomes = [&"reef"]
	d.creature_count = count
	d.roam_radius = roam
	return d


func test_places_declared_count_within_roam_radius() -> void:
	var d: SpawnerDef = _def(3, 4.0)
	var sp: HermitCrabSpawner = HermitCrabSpawner.new()
	sp.setup(d, 5)
	runner.add_child(sp)
	expect_eq(sp.creature_count(), 3)
	expect_eq(sp.get_child_count(), 3)
	var worst: float = 0.0
	for k: int in range(2000):
		sp.step(1.0)
		for s: CrabWalker in sp.crabs:
			worst = maxf(worst, s.position.length())
	expect(worst <= d.roam_radius, "hermit_crab stayed within %f of %f" % [worst, d.roam_radius])
	expect(worst > 0.0, "they moved")
	sp.queue_free()


func test_zero_count_places_none() -> void:
	var sp: HermitCrabSpawner = HermitCrabSpawner.new()
	sp.setup(_def(0, 4.0), 5)
	runner.add_child(sp)
	expect_eq(sp.creature_count(), 0)
	sp.queue_free()


func test_deterministic_for_seed_and_phases_differ() -> void:
	var a: HermitCrabSpawner = HermitCrabSpawner.new()
	var b: HermitCrabSpawner = HermitCrabSpawner.new()
	var c: HermitCrabSpawner = HermitCrabSpawner.new()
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
		if not a.crabs[i].position.is_equal_approx(b.crabs[i].position):
			same = false
		if not a.crabs[i].position.is_equal_approx(c.crabs[i].position):
			differs = true
	expect(same, "same seed, same positions")
	expect(differs, "different seed, different positions")
	expect(not a.crabs[0].position.is_equal_approx(a.crabs[1].position), "random phases")
	a.queue_free()
	b.queue_free()
	c.queue_free()


func test_hermit_crab_entry_spawns_via_decorator_tile() -> void:
	var d: SpawnerDef = load("res://assets/decorations/hermit_crab.tres") as SpawnerDef
	var tile: DecoratorTile = DecoratorTile.new()
	var p: Decorator.Placed = Decorator.Placed.new()
	p.def = d
	p.transform = Transform3D(Basis.IDENTITY, Vector3(10.0, -5.0, 20.0))
	var placed: Array[Decorator.Placed] = [p]
	tile.build(placed, {})
	expect_eq(tile.spawners.size(), 1)
	if tile.spawners.size() == 1:
		var sp: HermitCrabSpawner = tile.spawners[0] as HermitCrabSpawner
		expect(sp != null, "a HermitCrabSpawner")
		if sp != null:
			expect(sp.creature_count() <= d.creature_count)
			expect_eq(sp.position, Vector3(10.0, -5.0, 20.0))
	tile.free()


func test_placement_is_spawner_local_off_origin() -> void:
	var sp: HermitCrabSpawner = HermitCrabSpawner.new()
	sp.position = Vector3(500.0, 0.0, 300.0)
	sp.setup(_def(3, 4.0), 5)
	runner.add_child(sp)
	sp.step(2.0)
	expect_eq(sp.get_child_count(), 3)
	for c: Node in sp.get_children():
		var n: Node3D = c as Node3D
		expect(n.position.length() < 100.0, "creature stays beside its spawner, local %s" % n.position)
	sp.queue_free()
