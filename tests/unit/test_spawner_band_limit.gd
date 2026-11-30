extends TestCase
## The vertical roam limit on SpawnerDef: every pelagic spawner kind keeps its creatures inside the band's world y
## range, and an unset limit leaves roam as it was.

const ORIGIN_Y: float = -120.0
const BAND_LOW: float = -130.0
const BAND_HIGH: float = -118.0


func _def(limited: bool) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_band"
	d.creature_count = 4
	d.roam_radius = 40.0
	if limited:
		d.roam_y_min = BAND_LOW
		d.roam_y_max = BAND_HIGH
	return d


func _inside(y: float) -> bool:
	return y >= BAND_LOW - 0.001 and y <= BAND_HIGH + 0.001


func test_def_limit_helpers() -> void:
	expect(not _def(false).has_roam_limit())
	expect(_def(true).has_roam_limit())
	expect_near(_def(false).clamp_local_y(55.0, ORIGIN_Y), 55.0)
	expect_near(_def(true).clamp_local_y(100.0, ORIGIN_Y), BAND_HIGH - ORIGIN_Y)


func test_jelly_stays_in_band() -> void:
	var sp: JellySpawner = JellySpawner.new()
	sp.position.y = ORIGIN_Y
	sp.setup(_def(true), 3)
	runner.add_child(sp)
	for k: int in range(3000):
		sp.step(1.0)
		for j: Node3D in sp.jellies:
			expect(_inside(j.global_position.y), "jelly y %f" % j.global_position.y)
			if not _inside(j.global_position.y):
				break
	sp.queue_free()


func test_sailfish_stays_in_band() -> void:
	var sp: SailfishSpawner = SailfishSpawner.new()
	sp.position.y = ORIGIN_Y
	sp.setup(_def(true), 3)
	runner.add_child(sp)
	for k: int in range(2000):
		sp.step(1.0)
		for f: SailfishSwimmer in sp.fish:
			expect(_inside(f.global_position.y), "sailfish y %f" % f.global_position.y)
	sp.queue_free()


func test_squid_stays_in_band() -> void:
	var sp: SquidSpawner = SquidSpawner.new()
	sp.position.y = ORIGIN_Y
	sp.setup(_def(true), 3)
	runner.add_child(sp)
	for k: int in range(2000):
		sp.step(1.0)
		for s: SquidSwimmer in sp.squid:
			expect(_inside(s.global_position.y), "squid y %f" % s.global_position.y)
	sp.queue_free()


func test_school_stays_in_band() -> void:
	var sp: SchoolSpawner = SchoolSpawner.new()
	sp.position.y = ORIGIN_Y
	sp.setup(_def(true), 3)
	runner.add_child(sp)
	for k: int in range(1500):
		sp.school.step_once()
		for p: Vector3 in sp.school.state.positions:
			expect(_inside(p.y + ORIGIN_Y), "herring y %f" % (p.y + ORIGIN_Y))
	sp.queue_free()


func test_lanternfish_stays_in_band() -> void:
	var sp: LanternfishSpawner = LanternfishSpawner.new()
	sp.position.y = ORIGIN_Y
	sp.setup(_def(true), 3)
	runner.add_child(sp)
	for k: int in range(1500):
		sp.school.step_once()
		for p: Vector3 in sp.school.state.positions:
			expect(_inside(p.y + ORIGIN_Y), "lanternfish y %f" % (p.y + ORIGIN_Y))
	sp.queue_free()


func test_unset_limit_leaves_roam_unchanged() -> void:
	var a: SailfishSpawner = SailfishSpawner.new()
	a.setup(_def(false), 3)
	runner.add_child(a)
	var raised: bool = false
	for t: float in [0.0, 50.0, 400.0]:
		raised = raised or absf(a.position_at(0, t).y - SailfishSpawner.SWIM_HEIGHT) <= SailfishSpawner.BOB + 0.001
	expect(raised, "unlimited sailfish keeps its own height")
	var s: SchoolSpawner = SchoolSpawner.new()
	s.setup(_def(false), 3)
	runner.add_child(s)
	expect(not s.school.tuning.limit_y)
	a.queue_free()
	s.queue_free()
