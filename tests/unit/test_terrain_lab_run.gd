extends TestCase
## Terrain Lab run model: a stage cache keyed on input hashes, runs on a worker thread that a newer run replaces,
## per-stage status for the results panel, and the shortcut registry.

const TMP_DIR: String = "user://terrain_lab_run_test"


func _run_model() -> TerrainLabRunModel:
	var m: TerrainLabConfigModel = TerrainLabConfigModel.new(TMP_DIR)
	m.load_placeholder_stations()
	m.preset.cell_m = 30.0  # coarse map: the suite is near its time limit and these tests only need stages to run
	m.seed_model.set_value(7)
	var rm: TerrainLabRunModel = TerrainLabRunModel.new(m)
	runner.add_child(rm)
	return rm


func _wait_idle(rm: TerrainLabRunModel) -> void:
	var deadline: int = Time.get_ticks_msec() + 120000
	while rm.is_busy() and Time.get_ticks_msec() < deadline:
		await runner.get_tree().process_frame


func test_second_identical_run_recomputes_nothing() -> void:
	var rm: TerrainLabRunModel = _run_model()
	var first: TerrainOutput = rm.run_blocking()
	expect(first != null and first.height != null, "first run has a map")
	expect(not rm.last_computed.is_empty(), "first run computes stages")
	var again: TerrainOutput = rm.run_blocking()
	expect(rm.last_computed.is_empty(), "identical second run recomputes no stage: %s" % [rm.last_computed])
	expect_eq(again.ok, first.ok)
	expect_eq(again.height.data, first.height.data)
	expect_eq(again.placements.keys(), first.placements.keys())
	rm.free()


func test_matches_the_plain_generator() -> void:
	var rm: TerrainLabRunModel = _run_model()
	var got: TerrainOutput = rm.run_blocking()
	rm.run_blocking()
	var want: TerrainOutput = TerrainGenerator.generate(rm.config.preset, rm.config.stations, rm.config.rules, 7)
	expect_eq(got.ok, want.ok)
	expect_eq(got.stopped_at, want.stopped_at)
	expect_eq(got.height.data, want.height.data)
	expect_eq(got.placements.keys(), want.placements.keys())
	rm.free()


func test_feature_rule_edit_reruns_features_onward_only() -> void:
	var rm: TerrainLabRunModel = _run_model()
	rm.run_blocking()
	rm.config.rules.feature.vent_spacing_m += 25.0
	rm.run_blocking()
	for s: StringName in [&"landforms", &"early_gate", &"erosion", &"territory"]:
		expect(not rm.last_computed.has(s), "%s not recomputed" % s)
	expect(rm.last_computed.has(&"features"), "features recomputed")
	expect(rm.last_computed.has(&"placement") or rm.output.stopped_at == &"early_gate", "placement recomputed")
	rm.free()


func test_landform_edit_reruns_macro_stage() -> void:
	var rm: TerrainLabRunModel = _run_model()
	rm.run_blocking()
	rm.config.rules.landform.warp_amount_m += 5.0
	rm.run_blocking()
	expect(rm.last_computed.has(&"landforms"), "landforms recomputed")
	expect(rm.last_computed.has(&"erosion"), "erosion recomputed")
	rm.free()


func test_seed_change_recomputes_everything() -> void:
	var rm: TerrainLabRunModel = _run_model()
	rm.run_blocking()
	rm.config.seed_model.set_value(8)
	rm.run_blocking()
	for s: StringName in [&"landforms", &"early_gate", &"erosion", &"features", &"territory"]:
		expect(rm.last_computed.has(s), "%s recomputed" % s)
	rm.free()


func test_newer_run_replaces_one_in_flight() -> void:
	var rm: TerrainLabRunModel = _run_model()
	var delivered: Array[int] = []
	rm.run_finished.connect(func(o: TerrainOutput) -> void: delivered.append(o.seed_value))
	rm.start_run()
	expect(rm.stale, "stale once a run starts")
	rm.config.seed_model.set_value(9)
	rm.start_run()
	expect(rm.stale, "still stale with the newer run in flight")
	expect(rm.output == null, "nothing delivered yet")
	for r: Dictionary in rm.stage_status():
		expect_eq(r["state"], "stale")
	await _wait_idle(rm)
	expect_eq(delivered, [9] as Array[int])
	expect(not rm.stale, "fresh after delivery")
	expect_eq(rm.output.seed_value, 9)
	rm.free()


func test_stage_status_reports_time_and_fresh() -> void:
	var rm: TerrainLabRunModel = _run_model()
	for r: Dictionary in rm.stage_status():
		expect_eq(r["state"], "stale")
		expect_eq(r["ms"], -1)
	rm.run_blocking()
	var rows: Array[Dictionary] = rm.stage_status()
	expect_eq(rows[0]["stage"], &"landforms")
	for r: Dictionary in rows:
		if r["ms"] >= 0:
			expect_eq(r["state"], "fresh")
	expect((rows[0]["ms"] as int) >= 0, "landforms has a time")
	rm.free()


func test_runs_without_autoloads_or_game_scene() -> void:
	# The model is a plain Node holding Resources; nothing it touches is an autoload.
	var rm: TerrainLabRunModel = _run_model()
	var out: TerrainOutput = rm.run_blocking()
	expect(out != null and out.height != null, "ran from the unit harness alone")
	rm.free()


func test_hash_follows_content() -> void:
	var a: FeatureRules = FeatureRules.new()
	var b: FeatureRules = FeatureRules.new()
	expect_eq(TerrainLabStageCache.hash_resource(a), TerrainLabStageCache.hash_resource(b))
	b.vent_spacing_m += 1.0
	expect(TerrainLabStageCache.hash_resource(a) != TerrainLabStageCache.hash_resource(b), "edit changes hash")


func test_shortcut_defaults_do_not_collide() -> void:
	var s: TerrainLabShortcuts = TerrainLabShortcuts.new()
	expect(s.collisions().is_empty(), "no collisions")
	var seen: Dictionary = {}
	for id: StringName in s.actions():
		var d: String = s.describe(id)
		expect(d != "" and not seen.has(d), "%s has a unique binding" % id)
		seen[d] = true
		var b: Dictionary = s.binding(id)
		expect(b["alt"] and not (b["keycode"] >= KEY_F1 and b["keycode"] <= KEY_F12), "%s avoids the editor's Ctrl/F-key shortcuts" % id)
	print("terrain lab shortcut defaults (for the docs arc): ", seen.keys())


func test_shortcut_rebind_and_lookup() -> void:
	var s: TerrainLabShortcuts = TerrainLabShortcuts.new()
	var ev: InputEventKey = InputEventKey.new()
	ev.pressed = true
	ev.keycode = KEY_R
	ev.alt_pressed = true
	expect_eq(s.action_for(ev), TerrainLabShortcuts.RUN)
	ev.shift_pressed = true
	expect_eq(s.action_for(ev), TerrainLabShortcuts.RANDOMIZE_RUN)
	expect_eq(s.rebind(TerrainLabShortcuts.RUN, KEY_P, true, false), ERR_ALREADY_EXISTS)
	expect_eq(s.rebind(TerrainLabShortcuts.RUN, KEY_G, true, false), OK)
	expect_eq(s.rebind(&"nope", KEY_G, true, false), ERR_DOES_NOT_EXIST)
	var restored: TerrainLabShortcuts = TerrainLabShortcuts.new()
	restored.from_dict(s.to_dict())
	expect_eq(restored.binding(TerrainLabShortcuts.RUN)["keycode"], KEY_G)


func test_network_stage_matches_the_generator_and_reruns_alone() -> void:
	var rm: TerrainLabRunModel = _run_model()
	# The coarse test map is too small for the whole placeholder list; a few stations fit, on one of the first seeds.
	rm.config.stations.stations = rm.config.stations.stations.slice(0, 4)
	var got: TerrainOutput = null
	var seed_value: int = 0
	for s: int in range(1, 13):
		rm.config.seed_model.set_value(s)
		got = rm.run_blocking()
		seed_value = s
		if got.ok:
			break
	expect(got.ok, "a run reaches the network stage (last stopped at %s: %s)" % [got.stopped_at, got.reasons])
	if not got.ok:
		rm.free()
		return
	expect(got.network != null and not got.network.lines.is_empty(), "the run has a network")
	var want: TerrainOutput = TerrainGenerator.generate(rm.config.preset, rm.config.stations, rm.config.rules, seed_value,
			rm.config.network)
	expect_eq(got.network.digest(), want.network.digest(), "the lab's network is the generator's")
	expect(rm.stage_status().back()["stage"] == &"network", "network is the last stage row")
	rm.config.network.dead_line_fraction = 0.5
	var edited: TerrainOutput = rm.run_blocking()
	expect_eq(rm.last_computed, [&"network"] as Array[StringName], "a network edit reruns the network stage only")
	expect(edited.network.digest() != got.network.digest(), "the edit changed the network")
	expect_eq(got.formations.size(), want.formations.size(), "the lab's formations are the generator's")
	expect(got.height.data == want.height.data, "the lab's ground, cut back to the rock, is the generator's")
	rm.config.rules.formation.min_length_m = 5000.0
	var no_rock: TerrainOutput = rm.run_blocking()
	# The cut follows the formations, and the network is routed over the cut ground.
	expect_eq(rm.last_computed, [&"formations", &"rock_cut", &"network"] as Array[StringName],
			"a formation edit reruns the formations, the cut and the network")
	expect(no_rock.formations.is_empty(), "the edit changed the formations")
	rm.free()
