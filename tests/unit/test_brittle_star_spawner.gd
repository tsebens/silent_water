extends TestCase
## The brittle star spawner: a few crawlers inside the roam radius, deterministic for a seed.

const SCENE: String = "res://src/creature/brittle_star_spawner.tscn"


func _def(count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_brittle_star"
	d.creature_count = count
	d.roam_radius = roam
	return d


func _spawner(count: int, roam: float, seed_value: int) -> BrittleStarSpawner:
	var sp: BrittleStarSpawner = (load(SCENE) as PackedScene).instantiate() as BrittleStarSpawner
	sp.setup(_def(count, roam), seed_value)
	runner.add_child(sp)
	return sp


func test_places_at_most_declared_count_within_roam_radius() -> void:
	var sp: BrittleStarSpawner = _spawner(4, 6.0, 5)
	expect_eq(sp.creature_count(), 4)
	for c: SeaStarCrawler in sp.stars:
		expect(Vector2(c.position.x, c.position.z).length() <= 6.0, "starts inside the radius")
	sp.queue_free()


func test_step_pulls_strays_back() -> void:
	var sp: BrittleStarSpawner = _spawner(2, 6.0, 5)
	sp.stars[0].position = Vector3(50.0, 0.0, 0.0)
	sp.step(1.0)
	expect(Vector2(sp.stars[0].position.x, sp.stars[0].position.z).length() <= 6.0 + 0.0001, "clamped")
	sp.queue_free()


func test_deterministic_for_a_seed() -> void:
	var a: BrittleStarSpawner = _spawner(3, 6.0, 11)
	var b: BrittleStarSpawner = _spawner(3, 6.0, 11)
	for i: int in range(3):
		expect(a.stars[i].position.is_equal_approx(b.stars[i].position), "same position")
		expect(is_equal_approx(a.stars[i].get_step_phase(), b.stars[i].get_step_phase()), "same phase")
	a.queue_free()
	b.queue_free()


func test_clearing_frees_stars() -> void:
	var sp: BrittleStarSpawner = _spawner(3, 6.0, 5)
	var first: Node3D = sp.stars[0]
	sp.setup(_def(0, 6.0), 5)
	expect(not is_instance_valid(first), "old star freed")
	expect_eq(sp.creature_count(), 0)
	sp.queue_free()


func test_phases_differ() -> void:
	var sp: BrittleStarSpawner = _spawner(3, 6.0, 9)
	expect(not is_equal_approx(sp.stars[0].get_step_phase(), sp.stars[1].get_step_phase()), "phases differ")
	sp.queue_free()
