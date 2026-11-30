extends TestCase
## The sea cucumber spawner: a few creepers inside the roam radius, deterministic for a seed.

const SCENE: String = "res://src/creature/sea_cucumber_spawner.tscn"


func _def(count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_cucumber"
	d.creature_count = count
	d.roam_radius = roam
	return d


func _spawner(count: int, roam: float, seed_value: int) -> SeaCucumberSpawner:
	var sp: SeaCucumberSpawner = (load(SCENE) as PackedScene).instantiate() as SeaCucumberSpawner
	sp.setup(_def(count, roam), seed_value)
	runner.add_child(sp)
	return sp


func test_places_at_most_declared_count_within_roam_radius() -> void:
	var sp: SeaCucumberSpawner = _spawner(4, 6.0, 5)
	expect_eq(sp.creature_count(), 4)
	for c: SeaCucumberCreeper in sp.cucumbers:
		expect(Vector2(c.position.x, c.position.z).length() <= 6.0, "starts inside the radius")
	sp.queue_free()


func test_step_pulls_strays_back() -> void:
	var sp: SeaCucumberSpawner = _spawner(2, 6.0, 5)
	sp.cucumbers[0].position = Vector3(50.0, 0.0, 0.0)
	sp.step(1.0)
	expect(Vector2(sp.cucumbers[0].position.x, sp.cucumbers[0].position.z).length() <= 6.0 + 0.0001, "clamped")
	sp.queue_free()


func test_deterministic_for_a_seed() -> void:
	var a: SeaCucumberSpawner = _spawner(3, 6.0, 11)
	var b: SeaCucumberSpawner = _spawner(3, 6.0, 11)
	for i: int in range(3):
		expect(a.cucumbers[i].position.is_equal_approx(b.cucumbers[i].position), "same position")
		expect(is_equal_approx(a.cucumbers[i].get_phase(), b.cucumbers[i].get_phase()), "same phase")
	a.queue_free()
	b.queue_free()


func test_clearing_frees_cucumbers() -> void:
	var sp: SeaCucumberSpawner = _spawner(3, 6.0, 5)
	var first: Node3D = sp.cucumbers[0]
	sp.setup(_def(0, 6.0), 5)
	expect(not is_instance_valid(first), "old cucumber freed")
	expect_eq(sp.creature_count(), 0)
	sp.queue_free()


func test_phases_differ() -> void:
	var sp: SeaCucumberSpawner = _spawner(3, 6.0, 9)
	expect(not is_equal_approx(sp.cucumbers[0].get_phase(), sp.cucumbers[1].get_phase()), "phases differ")
	sp.queue_free()
