extends TestCase
## Integration tests for the apex monster in a real Game scene, offline.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var game: Game
var apex: ApexMonster
var controller: SubController
var contacts: int = 0
var near_misses: int = 0
var site: TerrainSite
var basin_y: float = 0.0


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	game.start_session()
	Acoustics.reset()
	apex = game.get_node("World/Apex") as ApexMonster
	controller = game.get_node("SubController") as SubController
	site = game.get_node("World/Site") as TerrainSite
	basin_y = _basin_y()
	controller.model.position = _inside_at(150.0)
	controller.model.tank_water_t = controller.model.tank_capacity_t * 0.5
	contacts = 0
	near_misses = 0
	apex.contact.connect(func() -> void: contacts += 1)
	apex.near_miss.connect(func(_d: float) -> void: near_misses += 1)


func after_each() -> void:
	Acoustics.occlusion_override = Callable()
	game.end_session()
	game.free()


## Open water above everything in the territory (its flood level plus a margin), capped below the surface.
func _basin_y() -> float:
	var top: float = -1.0e9
	var g: TerrainGrid = site.output.height
	for j: int in range(g.nz):
		for i: int in range(g.nx):
			if site.output.territory[j * g.nx + i] != 0:
				top = maxf(top, g.get_cell(i, j))
	return minf(top + 25.0, -15.0)


func _home() -> Vector3:
	var seed_pt: Vector3 = site.apex_seed_point()
	return Vector3(seed_pt.x, basin_y, seed_pt.z)


## A point inside the territory about [param dist] metres from the apex's home, at basin depth.
func _inside_at(dist: float, first: int = 0) -> Vector3:
	var h: Vector3 = _home()
	for k: int in range(32):
		var a: float = TAU * float(k + first) / 32.0
		var p: Vector3 = h + Vector3(cos(a), 0.0, sin(a)) * dist
		if site.in_territory(p.x, p.z):
			return p
	return h


## A point at least [param edge_m] metres past the territory edge, at basin depth.
func _outside_at(edge_m: float) -> Vector3:
	var h: Vector3 = _home()
	for k: int in range(32):
		var a: float = TAU * k / 32.0
		var dir: Vector3 = Vector3(cos(a), 0.0, sin(a))
		var r: float = 100.0
		while r < 1500.0:
			var p: Vector3 = h + dir * r
			var g: TerrainGrid = site.output.height
			if absf(p.x) > g.width_m() * 0.5 - 20.0 or absf(p.z) > g.length_m() * 0.5 - 20.0:
				break
			if site.territory_distance(p.x, p.z) >= edge_m:
				return p
			r += 10.0
	return h


## Face the apex along [param dir] from [param from_pos].
func _place_apex(from_pos: Vector3, dir: Vector3) -> void:
	apex.position = from_pos
	apex.basis = Basis.looking_at(dir.normalized())


func _frames(n: int) -> void:
	for i: int in range(n):
		await runner.get_tree().physics_frame


func _commit_toward(point: Vector3) -> void:
	apex.brain_enabled = false
	apex.brain.suspicion = 100.0
	apex.brain.has_heard = true
	apex.brain.last_heard = point
	apex.brain.state = SuspicionModel.State.COMMITTED


## The first test in this file also pays the process-wide terrain generation (`DiveTerrain.output()`, about
## 10.5 s, cached afterwards; #1368), not this test's own 600 frames (about 1 s).
func test_quiet_sub_is_not_noticed() -> void:
	apex.position = _home()
	await _frames(60 * 10)
	expect_eq(apex.state(), SuspicionModel.State.UNAWARE as int, "state %s" % SuspicionModel.state_name(apex.state()))


func test_loud_sub_draws_the_monster() -> void:
	# Both in the basin, open water between them.
	controller.model.position = _inside_at(150.0)
	apex.position = _home()
	for i: int in range(60 * 8):
		Acoustics.report_voice(NoiseLevel.from_db(85.0))  # Shouting.
		await runner.get_tree().physics_frame
	expect(apex.state() >= SuspicionModel.State.HUNTING, "shouting at 150 m should provoke a hunt, got %s" % SuspicionModel.state_name(apex.state()))
	expect(apex.brain.last_heard.distance_to(controller.model.position) < 60.0, "it knows roughly where we are")


func test_charge_at_sub_makes_contact() -> void:
	controller.model.position = _inside_at(120.0)
	_place_apex(_home(), controller.model.position - _home())
	_commit_toward(controller.model.position)
	var state_at_contact: Array[int] = [-1]
	apex.contact.connect(func() -> void: state_at_contact[0] = apex.state())
	await _frames(60 * 12)
	expect_eq(contacts, 1, "the charge should reach the sub")
	expect_eq(state_at_contact[0], SuspicionModel.State.CONTACT as int)


func test_charge_at_stale_position_misses() -> void:
	controller.model.position = _inside_at(120.0)
	var dir: Vector3 = controller.model.position - _home()
	_place_apex(_home(), dir)
	# It heard us 25 m to the side of where we really are.
	_commit_toward(controller.model.position + dir.normalized().cross(Vector3.UP) * 25.0)
	await _frames(60 * 15)
	expect_eq(contacts, 0, "a sub that moved and went quiet can be missed")
	expect(near_misses >= 1, "but it should be a near miss")


func test_monster_stays_in_territory() -> void:
	apex.speed_unaware = 50.0
	await _frames(60 * 10)
	expect(apex.territory.grow(0.01).has_point(apex.position), "monster at %s left its territory box" % apex.position)
	expect(site.in_territory(apex.position.x, apex.position.z), "monster at %s left the territory mask" % apex.position)
	expect(apex.position.y > site.height_at(apex.position.x, apex.position.z), "monster is above the ground")


func test_contact_loses_the_sub_then_resets_the_dive() -> void:
	var director: DiveDirector = game.get_node("DiveDirector") as DiveDirector
	var lights: Node3D = game.get_node("Interior/Lights") as Node3D
	controller.model.change_bilge(3.0)
	_place_apex(controller.model.position - Vector3(0, 0, 12), Vector3(0, 0, 1))
	_commit_toward(controller.model.position)
	await _frames(60)
	expect_eq(director.phase, DiveDirector.Phase.LOST)
	expect(not lights.visible, "lights die on contact")
	await _frames(int(60 * (DiveDirector.LOST_HOLD_SEC + 0.5)))
	expect_eq(director.phase, DiveDirector.Phase.DIVING)
	expect(lights.visible, "lights back after reset")
	expect_eq(controller.model.bilge_water_t, 0.0, "sub reset")
	expect(controller.enabled)
	expect_eq(apex.state(), SuspicionModel.State.UNAWARE as int)
	expect(apex.position.distance_to(apex.spawn_position) < 20.0, "monster back at its spawn")


func test_disabled_apex_is_gone() -> void:
	apex.set_active(false)
	expect(not apex.active)
	expect(apex.outside_db() < -1000.0, "silent")
	# Put it right on top of the sub and shout: nothing may happen.
	apex.position = controller.model.position + Vector3(0, 0, 5)
	for i: int in range(60 * 5):
		Acoustics.report_voice(NoiseLevel.from_db(90.0))
		await runner.get_tree().physics_frame
	expect_eq(contacts, 0, "no contact while disabled")
	expect_eq(apex.state(), SuspicionModel.State.UNAWARE as int, "no hearing while disabled")
	var cues: ThreatCues = game.get_node("ThreatCues") as ThreatCues
	await runner.get_tree().process_frame
	expect_eq(cues.proximity(), 0.0, "no felt cues while disabled")
	expect(not apex.visible, "hidden")


func test_reenabled_apex_starts_fresh() -> void:
	apex.set_active(false)
	apex.set_active(true)
	await _frames(2)
	expect(apex.active and apex.visible)
	expect(apex.position.distance_to(apex.spawn_position) < 5.0, "back home")
	expect_eq(apex.state(), SuspicionModel.State.UNAWARE as int)


# --- Hearing by detection and memory (M19.3) ---------------------------------

func _no_occlusion() -> void:
	Acoustics.occlusion_override = func(_a: Vector3, _b: Vector3) -> bool: return false
	Acoustics.seed_events(3)


func _emit_at(point: Vector3, intensity: float) -> void:
	Acoustics.emit_raw(point, intensity, &"mechanical", null)


func test_apex_registers_a_detector() -> void:
	expect(apex.detector.is_in_group(&"sound_detectors"))
	expect_eq(apex.detector.threshold_db, -apex.tuning.hearing_gain_db)


func test_apex_chases_the_loudest_memory() -> void:
	_no_occlusion()
	apex.brain_enabled = false
	apex.position = _home()
	apex.detector.world_position = apex.position
	var loud_at: Vector3 = _inside_at(60.0)
	_emit_at(_inside_at(40.0), 0.001)
	_emit_at(loud_at, 0.01)
	_emit_at(_inside_at(50.0), 0.003)
	var m: SoundMemory = apex.loudest_memory()
	expect(m != null)
	expect(m.position.distance_to(loud_at) <= m.uncertainty + 0.01, "the loudest fix is the one it chases")
	apex.brain_enabled = true
	await _frames(2)
	expect(apex.brain.last_heard.distance_to(m.position) < 0.01, "the brain's target is that memory")


func test_louder_event_elsewhere_draws_the_apex_away() -> void:
	_no_occlusion()
	apex.position = _home()
	apex.detector.world_position = apex.position
	var sub_pos: Vector3 = controller.model.position
	_emit_at(sub_pos, 0.01)
	await _frames(1)
	var near_sub: Vector3 = apex.brain.last_heard
	expect(near_sub.distance_to(sub_pos) <= apex.loudest_memory().uncertainty + 0.01, "first it points at the sub")
	var decoy: Vector3 = _inside_at(60.0, 16)
	_emit_at(decoy, 1.0)
	await _frames(1)
	expect(apex.brain.last_heard.distance_to(decoy) <= apex.loudest_memory().uncertainty + 0.01, "a louder event elsewhere takes over")
	expect(apex.brain.last_heard.distance_to(sub_pos) > 100.0, "and it is no longer the sub")


func test_memories_fade_and_a_stale_fix_is_dropped() -> void:
	_no_occlusion()
	apex.brain_enabled = false
	apex.position = _home()
	apex.detector.world_position = apex.position
	_emit_at(_inside_at(60.0), 0.01)
	expect(apex.loudest_memory() != null)
	var m: SoundMemory = apex.memories.memories[0]
	var store: SoundMemory.Store = apex.memories
	expect(store.weight(m, m.time + store.lifetime * 0.5) < store.weight(m, m.time), "weight falls with age")
	expect(store.loudest(m.time + store.lifetime + 1.0) == null, "past its lifetime the fix is dropped")
	expect_eq(store.memories.size(), 0)
	# A fresher, quieter memory beats an older, louder one once the old one has faded.
	var e: SoundEvent = SoundEvent.new()
	e.intensity = 1.0
	e.perceived_position = Vector3(1, 0, 0)
	store.add(e, 0.0)
	var q: SoundEvent = SoundEvent.new()
	q.intensity = 0.4
	q.perceived_position = Vector3(2, 0, 0)
	store.add(q, 15.0)
	expect_eq(store.loudest(15.0).position.x, 2.0, "recent beats stale")


func test_steady_sub_noise_reads_as_before() -> void:
	# The suspicion SNR derived from detections matches heard_at, every frame.
	Acoustics.occlusion_override = Callable()
	Acoustics.seed_events(5)
	apex.position = _home()
	apex.detector.world_position = apex.position
	var frame: SubFrame = game.get_tree().get_first_node_in_group(&"sub_frame") as SubFrame
	var worst: float = 0.0
	var heard_frames: int = 0
	for i: int in range(60 * 6):
		Acoustics.report_voice(NoiseLevel.from_db(80.0))
		await runner.get_tree().physics_frame
		if i < 90:
			continue  # Let the first events land.
		var old_snr: float = apex.brain.snr_db(Acoustics.heard_at(apex.position, frame), Acoustics.ambient_at(apex.position))
		if old_snr > 0.0:
			heard_frames += 1
			worst = maxf(worst, absf(apex.brain.last_snr_db - old_snr))
	expect(heard_frames > 0, "the sub is audible at this noise")
	expect(worst < 1.0, "detection SNR within 1 dB of the old one, worst %.2f" % worst)


# --- The territory edge (M5.19) ----------------------------------------------

func test_interest_is_whole_inside_the_territory_and_fades_past_the_edge() -> void:
	var inside: Vector3 = _inside_at(100.0)
	expect_eq(apex.interest_at(inside), 1.0, "inside, full interest")
	var out_100: Vector3 = _outside_at(100.0)
	var out_25: Vector3 = _outside_at(25.0)
	expect(apex.interest_at(out_25) < 0.5, "25 m past the edge it has lost most interest (%f)" % apex.interest_at(out_25))
	expect(apex.interest_at(out_100) < 0.05, "100 m past the edge it has lost almost all of it (%f)" % apex.interest_at(out_100))
	expect(apex.interest_at(out_100) < apex.interest_at(out_25), "and it falls with distance")


func _heard_weight(at: Vector3) -> float:
	apex.memories.clear()
	var e: SoundEvent = SoundEvent.new()
	e.intensity = 0.5
	e.perceived_position = at
	apex._on_heard(e)
	return apex.memories.memories[0].intensity


func test_a_sound_past_the_edge_weighs_less_than_the_same_sound_inside() -> void:
	expect_eq(_heard_weight(_inside_at(100.0)), 0.5, "inside the territory the memory keeps its weight")
	var far_w: float = _heard_weight(_outside_at(100.0))
	expect(far_w < 0.5 * 0.05, "100 m past the edge the weight is cut to almost nothing (%f)" % far_w)


func test_a_loud_sub_well_past_the_edge_does_not_draw_the_hunt() -> void:
	var out: Vector3 = _outside_at(150.0)
	controller.model.position = out
	apex.position = _home()
	expect(not site.in_territory(out.x, out.z), "the sub is outside the territory")
	for i: int in range(60 * 8):
		Acoustics.report_voice(NoiseLevel.from_db(85.0))
		await runner.get_tree().physics_frame
	expect(apex.state() < SuspicionModel.State.HUNTING, "no hunt over a sub 150 m past the edge, got %s" % SuspicionModel.state_name(apex.state()))
