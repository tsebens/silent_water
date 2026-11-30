extends TestCase
## LanternfishSpawner: declared count cap, roam radius, determinism for a seed, placement through a terrain tile.


func _def(count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_lanternfish"
	d.biomes = [&"reef"]
	d.creature_count = count
	d.roam_radius = roam
	return d


func test_places_declared_count_within_roam_radius() -> void:
	var d: SpawnerDef = _def(8, 12.0)
	var sp: LanternfishSpawner = LanternfishSpawner.new()
	sp.setup(d, 5)
	runner.add_child(sp)
	expect_eq(sp.creature_count(), 8)
	expect_eq(sp.school.fish.size(), 8)
	expect(sp.school.fish[0] is LanternfishSwimmer, "lanternfish swimmers")
	var worst: float = 0.0
	for k: int in range(600):
		sp.school.step_once()
		for p: Vector3 in sp.school.state.positions:
			worst = maxf(worst, p.length())
	expect(worst <= d.roam_radius, "fish stayed within %f of %f" % [worst, d.roam_radius])
	sp.queue_free()


func test_zero_count_places_none() -> void:
	var sp: LanternfishSpawner = LanternfishSpawner.new()
	sp.setup(_def(0, 12.0), 5)
	runner.add_child(sp)
	expect_eq(sp.creature_count(), 0)
	sp.queue_free()


func test_deterministic_for_seed() -> void:
	var a: LanternfishSpawner = LanternfishSpawner.new()
	var b: LanternfishSpawner = LanternfishSpawner.new()
	var c: LanternfishSpawner = LanternfishSpawner.new()
	a.setup(_def(6, 12.0), 11)
	b.setup(_def(6, 12.0), 11)
	c.setup(_def(6, 12.0), 12)
	runner.add_child(a)
	runner.add_child(b)
	runner.add_child(c)
	for k: int in range(100):
		a.school.step_once()
		b.school.step_once()
		c.school.step_once()
	expect_eq(a.school.state.positions, b.school.state.positions)
	expect(a.school.state.positions != c.school.state.positions, "different seed, different shoal")
	expect(a.school.state.positions[0] != a.school.state.positions[1], "fish differ")
	a.queue_free()
	b.queue_free()
	c.queue_free()


func test_lanternfish_entry_spawns_via_decorator_tile() -> void:
	var d: SpawnerDef = load("res://assets/decorations/lanternfish.tres") as SpawnerDef
	var tile: DecoratorTile = DecoratorTile.new()
	var p: Decorator.Placed = Decorator.Placed.new()
	p.def = d
	p.transform = Transform3D(Basis.IDENTITY, Vector3(10.0, -5.0, 20.0))
	var placed: Array[Decorator.Placed] = [p]
	tile.build(placed, {})
	expect_eq(tile.spawners.size(), 1)
	if tile.spawners.size() == 1:
		var sp: LanternfishSpawner = tile.spawners[0] as LanternfishSpawner
		expect(sp != null, "a LanternfishSpawner")
		if sp != null:
			expect(sp.creature_count() <= d.creature_count)
			expect_eq(sp.position, Vector3(10.0, -5.0, 20.0))
	tile.free()
