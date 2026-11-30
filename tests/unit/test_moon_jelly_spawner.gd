extends TestCase
## JellySpawner and the moon jelly DecorationDef: count cap, roam radius, cleanup, phases, registry and filtering.

const PATH: String = "res://assets/decorations/moon_jelly.tres"
const BIOMES: Array[StringName] = [&"reef", &"hard_ground", &"mud_flat", &"sediment_plain", &"vent_field"]


func _def(count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_jelly"
	d.biomes = [&"reef"]
	d.creature_count = count
	d.roam_radius = roam
	return d


func test_places_at_most_declared_count_within_roam_radius() -> void:
	var d: SpawnerDef = _def(4, 15.0)
	var sp: JellySpawner = JellySpawner.new()
	sp.setup(d, 5)
	runner.add_child(sp)
	expect(sp.creature_count() <= 4 and sp.creature_count() > 0, "at most the declared count")
	var worst: float = 0.0
	for k: int in range(1000):
		sp.step(2.0)
		for j: Node3D in sp.jellies:
			worst = maxf(worst, j.position.length())
	expect(worst <= d.roam_radius, "jellies stayed within %f of %f" % [worst, d.roam_radius])
	expect(worst > 0.0, "they drifted")
	sp.queue_free()


func test_clearing_frees_jellies() -> void:
	var sp: JellySpawner = JellySpawner.new()
	sp.setup(_def(3, 15.0), 5)
	runner.add_child(sp)
	var first: Node3D = sp.jellies[0]
	sp.setup(_def(0, 15.0), 5)
	expect(not is_instance_valid(first), "old jelly freed")
	expect_eq(sp.creature_count(), 0)
	sp.queue_free()


func test_instances_start_at_different_pulse_phases() -> void:
	var sp: JellySpawner = JellySpawner.new()
	sp.setup(_def(3, 15.0), 9)
	runner.add_child(sp)
	expect_eq(sp.pulses.size(), 3)
	if sp.pulses.size() == 3:
		expect(not is_equal_approx(sp.pulses[0].get_phase(), sp.pulses[1].get_phase()), "phases differ")
		expect(not is_equal_approx(sp.pulses[1].get_phase(), sp.pulses[2].get_phase()), "phases differ")
	sp.queue_free()


func test_registry_lists_entry() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	var found: bool = false
	for e: DecorationDef in reg.entries():
		if e.id == &"moon_jelly":
			found = true
	expect(found, "registry lists moon_jelly")


func test_entry_filters_by_biome_and_depth() -> void:
	var d: SpawnerDef = load(PATH) as SpawnerDef
	expect(d != null, "loads as a SpawnerDef")
	expect(not d.collides, "no collision")
	for b: StringName in BIOMES:
		expect(ResourceLoader.exists("res://assets/biomes/%s.tres" % b), "biome %s defined" % b)
		expect(d.fits(b, &"flat", 5.0, 0.0), "%s at 0 m" % b)
		expect(d.fits(b, &"steep", 80.0, 100.0), "%s at 100 m" % b)
		expect(not d.fits(b, &"flat", 5.0, 150.0), "%s not at 150 m" % b)
