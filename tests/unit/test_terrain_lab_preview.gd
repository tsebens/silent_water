extends TestCase
## Terrain Lab preview scene: the launcher's handoff round trip, the scene building from it, its camera model, the
## shortcut, and that nothing in the game refers to the scene.

const TMP: String = "user://terrain_lab_preview_test.tres"


func _config(seed_v: int) -> TerrainConfiguration:
	var m: TerrainLabConfigModel = TerrainLabConfigModel.new("user://terrain_lab_preview_test_dir")
	m.load_placeholder_stations()
	m.preset.cell_m = 40.0  # coarse: the suite is near its time limit
	m.seed_model.set_value(seed_v)
	return m.snapshot()


func after_each() -> void:
	if FileAccess.file_exists(TMP):
		DirAccess.remove_absolute(TMP)


func test_handoff_round_trips_configuration_and_seed() -> void:
	var c: TerrainConfiguration = _config(12345)
	expect_eq(TerrainLabPreviewLauncher.write_handoff(c, TMP), OK)
	var back: TerrainConfiguration = TerrainLabPreviewLauncher.read_handoff(TMP)
	expect(back != null, "handoff reads back")
	expect_eq(back.seed_value, 12345)
	expect_eq(back.preset.cell_m, 40.0)
	expect_eq(back.stations.stations.size(), c.stations.stations.size())
	expect_eq(back.rules.feature.vent_spacing_m, c.rules.feature.vent_spacing_m)


func test_missing_or_null_handoff_is_refused() -> void:
	expect(TerrainLabPreviewLauncher.read_handoff("user://no_such_handoff.tres") == null, "missing file reads as null")
	expect_eq(TerrainLabPreviewLauncher.write_handoff(null, TMP), ERR_INVALID_PARAMETER)


func test_scene_reads_the_handoff_to_the_same_inputs_and_builds() -> void:
	var c: TerrainConfiguration = _config(7)
	TerrainLabPreviewLauncher.write_handoff(c, TMP)
	var scene: TerrainLabPreviewScene = (load(TerrainLabPreviewLauncher.SCENE_PATH) as PackedScene).instantiate() as TerrainLabPreviewScene
	scene.handoff_path = TMP
	runner.add_child(scene)
	expect_eq(scene.problem, "")
	expect_eq(scene.config.seed_value, 7)
	expect_eq(scene.config.preset.cell_m, c.preset.cell_m)
	var want: TerrainOutput = TerrainGenerator.generate(c.preset, c.stations, c.rules, 7)
	expect_eq(scene.output.height.data, want.height.data)
	expect(scene.world.get_node_or_null("Dive/Site") == scene.site and scene.site != null, "the dive's terrain site is in the world")
	expect(scene.site.output == scene.output, "the site is built from the preview's output")
	expect(scene.site.detail_progress().y > 0, "the detail fill has begun")
	expect(scene.camera != null and scene.lighting != null and scene.water_path != null, "camera, light and water built")
	scene.free()


func test_scene_without_a_handoff_says_so() -> void:
	var scene: TerrainLabPreviewScene = (load(TerrainLabPreviewLauncher.SCENE_PATH) as PackedScene).instantiate() as TerrainLabPreviewScene
	scene.handoff_path = "user://no_such_handoff.tres"
	runner.add_child(scene)
	expect(scene.problem != "", "reports the missing handoff")
	expect(scene.camera == null, "builds nothing")
	scene.free()


func test_camera_model_moves_from_injected_input() -> void:
	var cam: TerrainLabFlyCamera = TerrainLabFlyCamera.new()
	cam.step(1.0, Vector3(0, 0, 1), false)
	expect_eq(cam.position, Vector3.ZERO)  # no movement until the look button is held
	cam.set_look_held(true)
	cam.step(1.0, Vector3(0, 0, 1), false)
	expect_near(cam.position.z, -TerrainLabFlyCamera.SPEED, 0.001)
	cam.step(1.0, Vector3(0, 1, 0), true)
	expect_near(cam.position.y, TerrainLabFlyCamera.SPEED * TerrainLabFlyCamera.FAST_FACTOR, 0.001)
	var yaw: float = cam.yaw
	cam.look(Vector2(100, 0))
	expect(cam.yaw < yaw, "mouse right turns right")


func test_preview_shortcut_is_registered_without_collisions() -> void:
	var s: TerrainLabShortcuts = TerrainLabShortcuts.new()
	expect(s.actions().has(TerrainLabShortcuts.OPEN_PREVIEW), "open_preview is registered")
	expect(s.describe(TerrainLabShortcuts.OPEN_PREVIEW) != "", "it has a binding")
	expect_eq(s.collisions().size(), 0)


func test_game_does_not_reference_the_preview() -> void:
	for root: String in ["res://src", "res://tests/scene_shot.gd"]:
		for f: String in _files(root):
			var text: String = FileAccess.get_file_as_string(f)
			expect(not text.contains("terrain_lab/preview") and not text.contains("TerrainLabPreview"), "%s refers to the preview" % f)
	expect(not FileAccess.get_file_as_string("res://project.godot").contains("preview_scene"), "project settings do not name it")


func _files(path: String) -> Array[String]:
	var out: Array[String] = []
	if FileAccess.file_exists(path):
		out.append(path)
		return out
	var d: DirAccess = DirAccess.open(path)
	if d == null:
		return out
	for sub: String in d.get_directories():
		out.append_array(_files("%s/%s" % [path, sub]))
	for f: String in d.get_files():
		if f.ends_with(".gd") or f.ends_with(".tscn") or f.ends_with(".tres"):
			out.append("%s/%s" % [path, f])
	return out


func test_decorations_toggle_streams_and_frees_the_sites_decoration() -> void:
	var c: TerrainConfiguration = _config(7)
	c.decorations = true
	TerrainLabPreviewLauncher.write_handoff(c, TMP)
	var back: TerrainConfiguration = TerrainLabPreviewLauncher.read_handoff(TMP)
	expect(back.decorations, "the toggle survives the handoff")
	var scene: TerrainLabPreviewScene = (load(TerrainLabPreviewLauncher.SCENE_PATH) as PackedScene).instantiate() as TerrainLabPreviewScene
	scene.handoff_path = TMP
	runner.add_child(scene)
	expect(scene.decorations_on, "decoration is on when the handoff asks for it")
	expect(scene.detail_summary().begins_with(" [detail "), "the hint counts the detail tiles")
	# The first tile nodes, nearest the start, without waiting for their 2 m fill: decoration seats on the macro ground
	# meanwhile, as in the game. (The whole map's tiles would take the suite's time.)
	for i: int in range(4):
		scene.site.build_tiles(0.0)
	# Decorate around the start, where the generator's biomes have props.
	scene.orbit_model.pivot = scene.site.start_point()
	scene.focus_site()
	scene.site.finish_decoration()
	expect(scene.site.decorated_tile_count() > 0, "tiles round the focus are decorated")
	scene.set_decorations(false)
	expect_eq(scene.site.decorated_tile_count(), 0, "toggling off frees the decoration")
	scene.set_decorations(true)
	scene.site.finish_decoration()
	expect(scene.site.decorated_tile_count() > 0, "toggling on places it again")
	scene.free()


func test_dive_build_has_the_network_and_structures() -> void:
	# The first seed whose map passes the gates: a map that fails one stops before the network stage.
	var c: TerrainConfiguration = _config(1)
	var seeds: Array[int] = []
	for k: int in range(1, 13):
		seeds.append(k)
	var out: TerrainOutput = TerrainGenerator.generate_first_viable(c.preset, c.stations, c.rules, seeds, c.network)
	expect(out.ok and out.network != null and not out.network.lines.is_empty(), "sanity: a seed laid a network")
	if out.network == null:
		return
	var dive: TerrainLabDiveBuild = TerrainLabDiveBuild.new()
	runner.add_child(dive)
	dive.build(c, out, false)
	expect(dive.network != null, "the network site is built")
	expect_eq(dive.network.line_count(), out.network.lines.size())
	expect_eq(dive.network.vault_count(), out.network.junctions.size())
	var plants: int = 0
	for j: NetworkJunction in out.network.junctions:
		if j.size == NetworkJunction.Size.PLANT:
			plants += 1
	print("    network: %d lines, %d junctions (%d plants), %d placements" % [out.network.lines.size(), out.network.junctions.size(), plants, out.placements.size()])
	var objective: TerrainPlacement.Placed = out.placements.get(DiveTerrain.OBJECTIVE_STATION) as TerrainPlacement.Placed
	expect(objective != null, "sanity: the objective site is placed")
	expect(dive.sensor_array != null, "the sensor array stands on the objective's pad")
	if dive.sensor_array != null and objective != null:
		expect_eq(dive.sensor_array.position, Vector3(objective.x, objective.y, objective.z))
	expect(dive.pads != null, "the other placed sites are outlined")
	if dive.pads != null:
		# One ring and one post per placed site but the objective.
		expect_eq((dive.pads.mesh as ImmediateMesh).get_surface_count(), 2 * (out.placements.size() - 1))
	dive.queue_free()
	await runner.get_tree().process_frame


func test_preview_starts_in_orbit_and_tab_swaps() -> void:
	var scene: TerrainLabPreviewScene = TerrainLabPreviewScene.new()
	expect(scene.orbit_mode, "starts in orbit mode")
	scene.toggle_camera_mode()
	expect(not scene.orbit_mode, "tab flies")
	scene.toggle_camera_mode()
	expect(scene.orbit_mode, "tab orbits")
	scene.free()


## A preview of [param c] on the macro ground only (these tests are about the camera, not the ground).
func _scene_from(c: TerrainConfiguration) -> TerrainLabPreviewScene:
	TerrainLabPreviewLauncher.write_handoff(c, TMP)
	var scene: TerrainLabPreviewScene = (load(TerrainLabPreviewLauncher.SCENE_PATH) as PackedScene).instantiate() as TerrainLabPreviewScene
	scene.handoff_path = TMP
	scene.detail = false
	runner.add_child(scene)
	return scene


func test_camera_round_trips_through_the_handoff() -> void:
	var first: TerrainLabPreviewScene = _scene_from(_config(7))
	var home: Vector3 = first.orbit_model.position()
	first.orbit_model.pivot += Vector3(11, 3, -7)
	first.orbit_model.yaw += 0.5
	first.toggle_camera_mode()
	first.camera_model.position += Vector3(1, 2, 3)
	var mode: bool = first.orbit_mode
	var pivot: Vector3 = first.orbit_model.pivot
	var yaw: float = first.orbit_model.yaw
	var fly: Vector3 = first.camera_model.position
	expect_eq(first.save_camera(), OK)
	first.free()
	# the lab writes the same configuration again: the camera survives
	var second: TerrainLabPreviewScene = _scene_from(_config(7))
	expect_eq(second.orbit_mode, mode)
	expect_eq(second.orbit_model.pivot, pivot)
	expect_near(second.orbit_model.yaw, yaw, 0.0001)
	expect_eq(second.camera_model.position, fly)
	expect(second.orbit_model.position() != home, "not the default view")
	second.free()


func test_changed_configuration_reopens_at_the_default_view() -> void:
	var first: TerrainLabPreviewScene = _scene_from(_config(7))
	var home: Vector3 = first.orbit_model.position()
	first.orbit_model.pivot += Vector3(11, 3, -7)
	first.save_camera()
	first.free()
	var other: TerrainLabPreviewScene = _scene_from(_config(8))
	expect(not other.config.has_camera, "camera dropped with the changed seed")
	var fresh: TerrainLabPreviewScene = _scene_from(_config(8))
	expect_eq(other.orbit_model.position(), fresh.orbit_model.position())
	expect(other.orbit_mode, "orbit mode")
	other.free()
	fresh.free()
	expect(home != Vector3.ZERO, "sanity")


func test_water_settings_default_to_the_lab_values_and_cycle_to_full() -> void:
	var w: TerrainLabWaterSettings = TerrainLabWaterSettings.new()
	expect_near(w.fog, 0.05)
	expect_near(w.darken, 0.10)
	w.cycle()
	expect_eq(w.fog, 1.0)
	expect_eq(w.darken, 1.0)
	w.cycle()
	expect_near(w.fog, 0.05)
	expect_near(w.darken, 0.10)
	w.step_fog(1)
	w.step_darken(-1)
	expect_near(w.fog, 0.10)
	expect_near(w.darken, 0.05)
	w.cycle()
	expect_near(w.fog, 0.05)


func test_preview_hint_names_the_water_keys() -> void:
	for h: String in [TerrainLabPreviewScene.HINT_ORBIT, TerrainLabPreviewScene.HINT_FLY]:
		expect(h.contains("G Lab/full water") and h.contains("[ ] fog") and h.contains("- = darkening"), "hint names the water keys")
