extends TestCase
## The black sea nettle spawner (the shared JellySpawner with its own exports) and its DecorationDef.

const SCENE: String = "res://src/creature/black_sea_nettle_spawner.tscn"
const PATH: String = "res://assets/decorations/black_sea_nettle.tres"


func _def(count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_nettle"
	d.biomes = [&"reef"]
	d.creature_count = count
	d.roam_radius = roam
	return d


func _spawner(count: int, roam: float, seed_value: int) -> JellySpawner:
	var sp: JellySpawner = (load(SCENE) as PackedScene).instantiate() as JellySpawner
	sp.setup(_def(count, roam), seed_value)
	runner.add_child(sp)
	return sp


func test_places_at_most_declared_count_within_roam_radius() -> void:
	var sp: JellySpawner = _spawner(3, 12.0, 5)
	expect(sp.creature_count() <= 3 and sp.creature_count() > 0, "at most the declared count")
	expect(sp.jellies[0].name.begins_with("BlackSeaNettle"), "spawns black sea nettles")
	var worst: float = 0.0
	for k: int in range(1000):
		sp.step(2.0)
		for j: Node3D in sp.jellies:
			worst = maxf(worst, j.position.length())
	expect(worst <= 12.0, "stayed within roam radius (%f)" % worst)
	expect(worst > 0.0, "they drifted")
	sp.queue_free()


func test_clearing_frees_jellies() -> void:
	var sp: JellySpawner = _spawner(3, 12.0, 5)
	var first: Node3D = sp.jellies[0]
	sp.setup(_def(0, 12.0), 5)
	expect(not is_instance_valid(first), "old jelly freed")
	expect_eq(sp.creature_count(), 0)
	sp.queue_free()


func test_instances_start_at_different_pulse_phases() -> void:
	var sp: JellySpawner = _spawner(3, 12.0, 9)
	expect_eq(sp.pulses.size(), 3)
	if sp.pulses.size() == 3:
		expect(sp.pulses[0].tuning.resource_path.ends_with("black_sea_nettle_pulse_tuning.tres"), "nettle tuning")
		expect(not is_equal_approx(sp.pulses[0].get_phase(), sp.pulses[1].get_phase()), "phases differ")
		expect(not is_equal_approx(sp.pulses[1].get_phase(), sp.pulses[2].get_phase()), "phases differ")
	sp.queue_free()


func test_registry_lists_entry() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for e: DecorationDef in reg.entries():
		if e.id == &"black_sea_nettle":
			found = true
	expect(found, "registry lists black_sea_nettle")


func test_entry_filters_by_biome_and_depth() -> void:
	var d: SpawnerDef = load(PATH) as SpawnerDef
	expect(d != null, "loads as a SpawnerDef")
	expect(not d.collides, "no collision")
	for b: StringName in [&"reef", &"hard_ground", &"mud_flat", &"sediment_plain", &"vent_field"]:
		expect(d.fits(b, &"flat", 5.0, 100.0), "%s at 100 m" % b)
		expect(d.fits(b, &"steep", 80.0, 200.0), "%s at 200 m" % b)
		expect(not d.fits(b, &"flat", 5.0, 99.0), "%s not at 99 m" % b)
		expect(not d.fits(b, &"flat", 5.0, 201.0), "%s not at 201 m" % b)
