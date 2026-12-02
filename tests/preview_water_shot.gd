class_name PreviewWaterShot
extends Node
## Review sheet of the Terrain Lab preview's water settings (#1968; needs a display, run under xvfb-run): the same view
## at about 300 m and 450 m deep, with the Lab defaults (top row) and with the game's full values (bottom row).
##   godot --path . res://tests/preview_water_shot.tscn -- [--out <png>] [--cell WxH] [--frames <n>]

const DEPTHS_M: Array[float] = [300.0, 450.0]
## The camera sits this far over the seabed.
const FLOOR_GAP_M: float = 20.0
const HANDOFF: String = "user://preview_water_shot.tres"

var _frames: int = 6


func _ready() -> void:
	var out_path: String = "res://preview_water_shot.png"
	var cell: Vector2i = Vector2i(640, 360)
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
		i += 1
	get_window().size = cell
	print("[shot] renderer: %s on %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	await _run(out_path, cell)


func _run(out_path: String, cell: Vector2i) -> void:
	var m: TerrainLabConfigModel = TerrainLabConfigModel.new("user://preview_water_shot_dir")
	m.load_placeholder_stations()
	TerrainLabPreviewLauncher.write_handoff(m.snapshot(), HANDOFF)
	var scene: TerrainLabPreviewScene = (load(TerrainLabPreviewLauncher.SCENE_PATH) as PackedScene).instantiate() as TerrainLabPreviewScene
	scene.handoff_path = HANDOFF
	add_child(scene)
	if scene.problem != "":
		push_error(scene.problem)
		get_tree().quit(1)
		return
	var g: TerrainGrid = scene.output.height
	var lo: float = g.data[0]
	var hi: float = lo
	for v: float in g.data:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	print("[shot] terrain height %.0f .. %.0f m" % [lo, hi])
	scene.orbit_mode = false
	scene.hint_label.visible = false
	var sheet: Image = Image.create(cell.x * DEPTHS_M.size(), cell.y * 2, false, Image.FORMAT_RGB8)
	for row: int in 2:
		if row == 1:
			scene.change_water(scene.water.cycle)
		for col: int in DEPTHS_M.size():
			var at: Vector2 = _floor_at(g, -(DEPTHS_M[col] + FLOOR_GAP_M))
			scene.camera_model.position = Vector3(at.x, -DEPTHS_M[col], at.y)
			scene.camera_model.yaw = atan2(at.x, at.y)  # faces the map centre
			scene.camera_model.pitch = -0.2
			scene._apply_camera()
			for f: int in _frames:
				await get_tree().process_frame
			var im: Image = get_viewport().get_texture().get_image()
			im.convert(Image.FORMAT_RGB8)
			im.resize(cell.x, cell.y)
			sheet.blit_rect(im, Rect2i(Vector2i.ZERO, cell), Vector2i(col * cell.x, row * cell.y))
			print("[shot] %s, %.0f m: %s" % ["Lab defaults" if row == 0 else "full", DEPTHS_M[col], scene.water.summary()])
	var err: Error = sheet.save_png(out_path)
	print("[shot] wrote %s (%d)" % [out_path, err])
	get_tree().quit(0 if err == OK else 1)


## The (x, z) of the map cell whose floor is closest to `height_m`, away from the map's edge.
func _floor_at(g: TerrainGrid, height_m: float) -> Vector2:
	var best: Vector2 = Vector2.ZERO
	var best_err: float = INF
	for j: int in range(4, g.nz - 4):
		for i: int in range(4, g.nx - 4):
			var e: float = absf(g.get_cell(i, j) - height_m)
			if e < best_err:
				best_err = e
				best = g.cell_to_world(i, j)
	return best
