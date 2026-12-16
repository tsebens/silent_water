class_name LabPreviewShot
extends Node
## Review sheet of the Terrain Lab preview's full dive build (#2389; needs a display, run under xvfb-run): the default
## configuration, its detail ground filled in and decoration placed, seen from the preview's default overview, from
## 30 m over the start looking out, from a diver's height (2 m) at the start, then the structures (#2391): a field
## junction, the power plant and the objective's sensor array, each from in front and above, and a chasm wall's rim
## cap from the game's chasm camera (M36.7). It uses the first seed from
## the default configuration's whose map passes the generator's gates, since a failed map has no network.
##   godot --path . res://tests/lab_preview_shot.tscn -- [--out <png>] [--cell WxH] [--frames <n>] [--full-water] [--drape-boxes]
## `--full-water` draws the game's full fog and darkening instead of the Lab's light defaults. `--drape-boxes` turns on
## the Formation rules' drape boxes, so the formations show as their draped boxes (spike #2484).

const HANDOFF: String = "user://lab_preview_shot.tres"
## Eye height (m) over the ground at the start, and how far ahead (m) it looks, per low view.
const LOW_VIEWS: Array[Vector2] = [Vector2(30.0, 90.0), Vector2(2.0, 14.0)]
## How far off (m) and how high over its ground (m) the camera stands for a structure: a field junction, the plant, the
## sensor array.
const STRUCTURE_VIEWS: Array[Vector2] = [Vector2(14.0, 6.0), Vector2(60.0, 30.0), Vector2(30.0, 14.0)]

var _frames: int = 8


func _ready() -> void:
	var out_path: String = "res://lab_preview_shot.png"
	var cell: Vector2i = Vector2i(640, 360)
	var full_water: bool = false
	var drape_boxes: bool = false
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < args.size():
		match args[i]:
			"--out":
				i += 1
				out_path = args[i]
			"--cell":
				i += 1
				var p: PackedStringArray = args[i].split("x")
				cell = Vector2i(int(p[0]), int(p[1]))
			"--frames":
				i += 1
				_frames = int(args[i])
			"--full-water":
				full_water = true
			"--drape-boxes":  # the formations as their draped boxes (spike #2484)
				drape_boxes = true
		i += 1
	get_window().size = cell
	print("[shot] renderer: %s on %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	await _run(out_path, cell, full_water, drape_boxes)


func _run(out_path: String, cell: Vector2i, full_water: bool, drape_boxes: bool = false) -> void:
	var m: TerrainLabConfigModel = TerrainLabConfigModel.new("user://lab_preview_shot_dir")
	m.load_placeholder_stations()
	var c: TerrainConfiguration = m.snapshot()
	c.decorations = true
	if drape_boxes:
		c.rules.formation.drape_boxes = true
	# The first seed from the configuration's whose map passes the gates: one that fails stops before the network.
	for k: int in range(20):
		var probe: TerrainOutput = TerrainGenerator.generate(c.preset, c.stations, c.rules, c.seed_value + k, c.network, false)
		if probe.ok:
			c.seed_value += k
			break
	TerrainLabPreviewLauncher.write_handoff(c, HANDOFF)
	var scene: TerrainLabPreviewScene = (load(TerrainLabPreviewLauncher.SCENE_PATH) as PackedScene).instantiate() as TerrainLabPreviewScene
	scene.handoff_path = HANDOFF
	add_child(scene)
	if scene.problem != "":
		push_error(scene.problem)
		get_tree().quit(1)
		return
	if full_water:
		scene.change_water(scene.water.cycle)
	print("[shot] seed %d: ok %s, stopped at %s %s" % [scene.output.seed_value, scene.output.ok, scene.output.stopped_at, ", ".join(scene.output.reasons)])
	var t0: int = Time.get_ticks_msec()
	scene.site.finish_detail()
	print("[shot] detail filled in %d ms: %s" % [Time.get_ticks_msec() - t0, scene.detail_summary()])
	scene.hint_label.visible = false
	var shots: Array[Image] = []
	scene.snap_camera()
	scene.focus_site()
	scene.site.finish_formations()
	shots.append(await _grab(scene, cell))
	var start: Vector3 = scene.site.start_point()
	# Look from the start toward the map's centre, so the view runs over the map rather than off its edge.
	var toward: Vector2 = Vector2(-start.x, -start.z).normalized() if Vector2(start.x, start.z).length() > 1.0 else Vector2(0.0, -1.0)
	scene.orbit_mode = false
	for v: Vector2 in LOW_VIEWS:
		var ground: float = scene.site.height_at(start.x, start.z)
		var ahead: Vector2 = Vector2(start.x, start.z) + toward * v.y
		var eye: Vector3 = Vector3(start.x, ground + v.x, start.z)
		var target: Vector3 = Vector3(ahead.x, scene.site.height_at(ahead.x, ahead.y), ahead.y)
		var dir: Vector3 = (target - eye).normalized()
		scene.camera_model.position = eye
		scene.camera_model.yaw = atan2(-dir.x, -dir.z)
		scene.camera_model.pitch = asin(dir.y)
		scene._apply_camera()
		scene.focus_site()
		scene.site.finish_decoration()
		scene.site.finish_formations()
		print("[shot] %.0f m over the start: %d decorated tiles, %d formation stretches" % [v.x,
				scene.site.decorated_tile_count(), scene.site.formations.built_count() if scene.site.formations != null else 0])
		shots.append(await _grab(scene, cell))
	var targets: Array[Vector3] = [_junction_at(scene, NetworkJunction.Size.FIELD), _junction_at(scene, NetworkJunction.Size.PLANT),
			scene.dive.sensor_array.position if scene.dive.sensor_array != null else Vector3.INF]
	for k: int in targets.size():
		if targets[k] == Vector3.INF:
			print("[shot] structure %d: none on this map" % k)
			continue
		var at: Vector3 = targets[k]
		var v: Vector2 = STRUCTURE_VIEWS[k]
		var eye: Vector3 = at + Vector3(v.x * 0.6, 0.0, v.x * 0.8)
		eye.y = scene.site.height_at(eye.x, eye.z) + v.y
		var dir: Vector3 = (at + Vector3(0.0, 2.0, 0.0) - eye).normalized()
		scene.camera_model.position = eye
		scene.camera_model.yaw = atan2(-dir.x, -dir.z)
		scene.camera_model.pitch = asin(dir.y)
		scene._apply_camera()
		scene.focus_site()
		scene.site.finish_decoration()
		scene.site.finish_formations()
		shots.append(await _grab(scene, cell))
	# A chasm wall's rim cap (M36.7), from the game's chasm camera.
	var cv: Dictionary = WorldShot.chasm_view(scene.output)
	if bool(cv["found"]):
		var eye: Vector3 = cv["pos"]
		var dir: Vector3 = ((cv["look"] as Vector3) - eye).normalized()
		scene.camera_model.position = eye
		scene.camera_model.yaw = atan2(-dir.x, -dir.z)
		scene.camera_model.pitch = asin(dir.y)
		scene._apply_camera()
		scene.focus_site()
		scene.site.finish_decoration()
		scene.site.finish_formations()
		print("[shot] chasm rim at x=%.0f z=%.0f" % [(cv["look"] as Vector3).x, (cv["look"] as Vector3).z])
		shots.append(await _grab(scene, cell))
	else:
		print("[shot] chasm: no capped chasm wall on this map")
	var columns: int = 3
	var rows: int = ceili(shots.size() / float(columns))
	var sheet: Image = Image.create(cell.x * columns, cell.y * rows, false, Image.FORMAT_RGB8)
	for k: int in shots.size():
		sheet.blit_rect(shots[k], Rect2i(Vector2i.ZERO, cell), Vector2i((k % columns) * cell.x, (k / columns) * cell.y))
	var err: Error = sheet.save_png(out_path)
	print("[shot] wrote %s (%s)" % [out_path, error_string(err)])
	get_tree().quit(0 if err == OK else 1)


## Where the first junction of [param size] stands, or Vector3.INF when the map has none.
func _junction_at(scene: TerrainLabPreviewScene, size: int) -> Vector3:
	if scene.output.network == null:
		return Vector3.INF
	for j: NetworkJunction in scene.output.network.junctions:
		if j.size == size:
			var v: JunctionVault = scene.dive.network.vault(j.id)
			return v.global_position if v != null else Vector3.INF
	return Vector3.INF


func _grab(scene: TerrainLabPreviewScene, cell: Vector2i) -> Image:
	for f: int in _frames:
		scene.focus_site()
		await RenderingServer.frame_post_draw
	var im: Image = get_viewport().get_texture().get_image()
	im.convert(Image.FORMAT_RGB8)
	im.resize(cell.x, cell.y)
	return im
