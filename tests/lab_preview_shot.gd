class_name LabPreviewShot
extends Node
## Review sheet of the Terrain Lab preview's full dive build (#2389; needs a display, run under xvfb-run): the default
## configuration, its detail ground filled in and decoration placed, seen from the preview's default overview, from
## 30 m over the start looking out, and from a diver's height (2 m) at the start.
##   godot --path . res://tests/lab_preview_shot.tscn -- [--out <png>] [--cell WxH] [--frames <n>] [--full-water]
## `--full-water` draws the game's full fog and darkening instead of the Lab's light defaults.

const HANDOFF: String = "user://lab_preview_shot.tres"
## Eye height (m) over the ground at the start, and how far ahead (m) it looks, per low view.
const LOW_VIEWS: Array[Vector2] = [Vector2(30.0, 90.0), Vector2(2.0, 14.0)]

var _frames: int = 8


func _ready() -> void:
	var out_path: String = "res://lab_preview_shot.png"
	var cell: Vector2i = Vector2i(640, 360)
	var full_water: bool = false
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
		i += 1
	get_window().size = cell
	print("[shot] renderer: %s on %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	await _run(out_path, cell, full_water)


func _run(out_path: String, cell: Vector2i, full_water: bool) -> void:
	var m: TerrainLabConfigModel = TerrainLabConfigModel.new("user://lab_preview_shot_dir")
	m.load_placeholder_stations()
	var c: TerrainConfiguration = m.snapshot()
	c.decorations = true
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
	var t0: int = Time.get_ticks_msec()
	scene.site.finish_detail()
	print("[shot] detail filled in %d ms: %s" % [Time.get_ticks_msec() - t0, scene.detail_summary()])
	scene.hint_label.visible = false
	var shots: Array[Image] = []
	scene.snap_camera()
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
		print("[shot] %.0f m over the start: %d decorated tiles" % [v.x, scene.site.decorated_tile_count()])
		shots.append(await _grab(scene, cell))
	var sheet: Image = Image.create(cell.x * shots.size(), cell.y, false, Image.FORMAT_RGB8)
	for k: int in shots.size():
		sheet.blit_rect(shots[k], Rect2i(Vector2i.ZERO, cell), Vector2i(k * cell.x, 0))
	var err: Error = sheet.save_png(out_path)
	print("[shot] wrote %s (%s)" % [out_path, error_string(err)])
	get_tree().quit(0 if err == OK else 1)


func _grab(scene: TerrainLabPreviewScene, cell: Vector2i) -> Image:
	for f: int in _frames:
		scene.focus_site()
		await RenderingServer.frame_post_draw
	var im: Image = get_viewport().get_texture().get_image()
	im.convert(Image.FORMAT_RGB8)
	im.resize(cell.x, cell.y)
	return im
