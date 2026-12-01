extends TestCase
## GroundCreatureGuard: ground-walking creatures follow the ground and stay out of the sub's hull (#1795).


func _def(count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_ground_creature"
	d.biomes = [&"reef"]
	d.creature_count = count
	d.roam_radius = roam
	return d


func _slope(x: float, z: float) -> float:
	return 0.3 * x - 0.1 * z - 20.0


func _flat(_x: float, _z: float) -> float:
	return -20.0


func _hull_at(origin: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY, origin)


func _spawner(count: int, at: Vector3, ground: Callable, seed_value: int) -> HermitCrabSpawner:
	var sp: HermitCrabSpawner = HermitCrabSpawner.new()
	sp.position = at
	sp.ground = ground
	sp.setup(_def(count, 6.0), seed_value)
	runner.add_child(sp)
	return sp


func _any_inside(sp: HermitCrabSpawner) -> bool:
	for c: CrabWalker in sp.crabs:
		if GroundCreatureGuard.inside(sp.global_position + c.position):
			return true
	return false


func test_hull_resting_over_spawner_keeps_creatures_out() -> void:
	GroundCreatureGuard.clear()
	var at: Vector3 = Vector3(0.0, -20.0, 0.0)
	# The hull's centre sits a hull half-height above the ground, so the spawner is under it.
	GroundCreatureGuard.set_hull(_hull_at(Vector3(0.0, -20.0 + SubLayout.hull_size().y / 2.0 - SubLayout.hull_centre_y(), 0.0)))
	var sp: HermitCrabSpawner = _spawner(4, at, Callable(self, "_flat"), 9)
	var bad: int = 0
	if _any_inside(sp):
		bad += 1
	for k: int in range(2000):
		sp.step(1.0)
		if _any_inside(sp):
			bad += 1
	expect_eq(bad, 0, "no creature inside the padded hull at any step")
	sp.queue_free()
	GroundCreatureGuard.clear()


func test_sub_moving_onto_a_crab_ejects_it() -> void:
	GroundCreatureGuard.clear()
	var sp: HermitCrabSpawner = _spawner(3, Vector3(0.0, -20.0, 0.0), Callable(self, "_flat"), 4)
	sp.step(10.0)
	var target: Vector3 = sp.global_position + sp.crabs[0].position
	GroundCreatureGuard.set_hull(_hull_at(Vector3(target.x, target.y + SubLayout.hull_size().y / 2.0 - SubLayout.hull_centre_y(), target.z)))
	expect(GroundCreatureGuard.inside(target), "the crab is under the hull now")
	sp.step(1.0)
	expect(not _any_inside(sp), "no crab ended inside the hull")
	sp.queue_free()
	GroundCreatureGuard.clear()


func test_creatures_follow_sloped_ground() -> void:
	GroundCreatureGuard.clear()
	var sp: HermitCrabSpawner = _spawner(3, Vector3(5.0, _slope(5.0, 5.0), 5.0), Callable(self, "_slope"), 2)
	var worst: float = 0.0
	for k: int in range(200):
		sp.step(1.0)
		for c: CrabWalker in sp.crabs:
			var w: Vector3 = sp.global_position + c.position
			worst = maxf(worst, absf(w.y - _slope(w.x, w.z)))
	expect(worst <= 0.05, "creature y within 0.05 of the ground (%f)" % worst)
	var tilted: bool = false
	for c: CrabWalker in sp.crabs:
		if c.transform.basis.y.dot(Vector3.UP) < 0.999:
			tilted = true
	expect(tilted, "creatures lean to the slope")
	sp.queue_free()


func test_placements_inside_hull_are_skipped() -> void:
	GroundCreatureGuard.clear()
	GroundCreatureGuard.set_hull(_hull_at(Vector3(0.0, 0.0, 0.0)))
	var d: SpawnerDef = load("res://assets/decorations/hermit_crab.tres") as SpawnerDef
	var tile: DecoratorTile = DecoratorTile.new()
	var inside: Decorator.Placed = Decorator.Placed.new()
	inside.def = d
	inside.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, SubLayout.hull_centre_y(), 0.0))
	var outside: Decorator.Placed = Decorator.Placed.new()
	outside.def = d
	outside.transform = Transform3D(Basis.IDENTITY, Vector3(500.0, 0.0, 500.0))
	var placed: Array[Decorator.Placed] = [inside, outside]
	tile.build(placed, {})
	expect_eq(tile.spawners.size(), 1, "only the seat outside the hull is built")
	tile.free()
	GroundCreatureGuard.clear()


func test_inactive_guard_changes_nothing() -> void:
	GroundCreatureGuard.clear()
	expect(not GroundCreatureGuard.inside(Vector3.ZERO), "inactive guard is never inside")
