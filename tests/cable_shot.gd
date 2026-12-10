class_name CableShot
extends Node
## Review sheet of the seabed cables as a generated dive lays them (#2307; needs a display, run under xvfb-run):
## one column per gauge (field, trunk, hub), three rows: beside the cable at a diver's eye height, looking along it
## from just above the ground, and from 4 m overhead. A dive suit stands beside each cable for scale.
##   godot --path . res://tests/cable_shot.tscn -- [--out <png>] [--cell WxH] [--frames <n>] [--seed <n>]
##       [--along <0..1>] [--macro] [--crossing]
## `--crossing` adds a fourth row: the first place two cables cross, from beside each of them.
## `--macro` skips the 2 m detail pass (faster; the ground is then the coarse macro mesh).

const DIVER: String = "res://assets/models/equipment/dive_suit_tripo/dive_suit_tripo.tscn"

var _frames: int = 8
var _crossing: bool = false


func _ready() -> void:
	var out_path: String = "res://cable_shot.png"
	var cell: Vector2i = Vector2i(640, 360)
	var seed_value: int = DiveTerrain.DEFAULT_SEED
	var along: float = 0.4
	var detail: bool = true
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
			"--seed":
				i += 1
				seed_value = int(args[i])
			"--along":
				i += 1
				along = float(args[i])
			"--macro":
				detail = false
			"--crossing":
				_crossing = true
		i += 1
	get_window().size = cell
	print("[shot] renderer: %s on %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	await _run(out_path, cell, seed_value, along, detail)


func _run(out_path: String, cell: Vector2i, seed_value: int, along: float, detail: bool) -> void:
	DiveTerrain.with_network = true
	var out: TerrainOutput = DiveTerrain.output(seed_value)
	if out == null or out.network == null:
		print("[shot] no network for seed %d" % seed_value)
		get_tree().quit(1)
		return
	RenderingServer.global_shader_parameter_set(&"world_depth_row", Vector4(0, 1, 0, -5.0))
	RenderingServer.global_shader_parameter_set(&"world_ambient", Vector3(0.05, 0.1, 0.13))
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Palette.main().color(&"floor_mud").darkened(0.7)
	env.fog_enabled = true
	env.fog_light_color = env.background_color
	env.fog_density = 0.015
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var ground: TerrainSite = TerrainSite.new()
	add_child(ground)
	ground.build(out)
	var site: NetworkSite = NetworkSite.new()
	add_child(site)
	if detail:
		ground.begin_detail(DiveTerrain.stations(), DiveTerrain.preset(), DiveTerrain.dive_rules(seed_value), seed_value)
		ground.finish_detail()
	site.build(out.network, ground)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 65.0
	cam.near = 0.05
	cam.far = 300.0
	add_child(cam)
	# The world's sun is absorbed by depth; a lamp on the camera stands in for a diver's torch.
	var lamp: OmniLight3D = OmniLight3D.new()
	lamp.light_energy = 0.5
	lamp.omni_range = 40.0
	lamp.position = Vector3(0.0, 0.3, 0.0)
	cam.add_child(lamp)
	cam.current = true
	var diver: Node3D = (load(DIVER) as PackedScene).instantiate() as Node3D
	add_child(diver)
	var rows: Array = [[], [], []]
	for gauge: int in [1, 2, 3]:
		var pts: PackedVector3Array = _cable_of(site, out.network, gauge)
		if pts.size() < 8:
			print("[shot] no line of gauge %d" % gauge)
			continue
		var k: int = clampi(int(pts.size() * along), 2, pts.size() - 5)
		var at: Vector3 = pts[k]
		var dir: Vector3 = (pts[k + 3] - pts[k - 2]).normalized()
		var side: Vector3 = dir.cross(Vector3.UP).normalized()
		var eyes: Array[Vector3] = [at + side * 3.2 + Vector3(0, 1.3, 0), at - dir * 2.5 + side * 0.6 + Vector3(0, 0.7, 0),
				at + Vector3(0.01, 4.0, 0)]
		var targets: Array[Vector3] = [at + Vector3(0, 0.7, 0), at + dir * 2.0 + Vector3(0, 0.4, 0), at]
		# A diver stands just past the cable, facing the first camera, for scale.
		var feet: Vector3 = at - side * 0.6 + dir * 0.8
		feet.y = ground.height_at(feet.x, feet.z)
		diver.look_at_from_position(feet, feet - Vector3(side.x, 0.0, side.z), Vector3.UP)
		for r: int in 3:
			var eye: Vector3 = eyes[r]
			eye.y = maxf(eye.y, ground.height_at(eye.x, eye.z) + 0.4)
			cam.look_at_from_position(eye, targets[r], Vector3.UP if r < 2 else dir)
			for f: int in range(_frames):
				await RenderingServer.frame_post_draw
			(rows[r] as Array).append(get_viewport().get_texture().get_image())
	if _crossing:
		rows.append([])
		var x: Array = _first_crossing(site, out.network)
		if x.is_empty():
			print("[shot] no crossing")
		else:
			var at: Vector3 = x[0]
			for dir: Vector3 in [x[1] as Vector3, x[2] as Vector3, Vector3(0.01, 0, 0)]:
				var side: Vector3 = dir.cross(Vector3.UP).normalized()
				var eye: Vector3 = at + side * 3.0 + Vector3(0, 1.4, 0) if dir.x != 0.01 else at + Vector3(0.01, 5.0, 0)
				eye.y = maxf(eye.y, ground.height_at(eye.x, eye.z) + 0.4)
				cam.look_at_from_position(eye, at, Vector3.UP if dir.x != 0.01 else Vector3.FORWARD)
				diver.visible = false
				for f: int in range(_frames):
					await RenderingServer.frame_post_draw
				(rows[3] as Array).append(get_viewport().get_texture().get_image())
	var cols: int = maxi((rows[0] as Array).size(), 1)
	var sheet: Image = Image.create(cell.x * cols, cell.y * rows.size(), false, Image.FORMAT_RGB8)
	for r: int in rows.size():
		for c: int in (rows[r] as Array).size():
			var im: Image = rows[r][c] as Image
			im.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(c * cell.x, r * cell.y))
	var err: Error = sheet.save_png(out_path)
	print("[shot] wrote %s (%s)" % [out_path, error_string(err)])
	get_tree().quit(0 if err == OK else 1)


## Seated centre points of the longest line of [param gauge].
func _cable_of(site: NetworkSite, rec: NetworkRecord, gauge: int) -> PackedVector3Array:
	var best: PackedVector3Array = PackedVector3Array()
	for l: NetworkLine in rec.lines:
		if l.gauge == gauge and site.cable_points(l.id).size() > best.size():
			best = site.cable_points(l.id)
	return best


## The first place (by line id) where two cables pass within the sum of their radii in plan: [point, direction of
## the lower cable, direction of the upper one], or empty.
func _first_crossing(site: NetworkSite, rec: NetworkRecord) -> Array:
	for a: NetworkLine in rec.lines:
		var pa: PackedVector3Array = site.cable_points(a.id)
		for b: NetworkLine in rec.lines:
			if b.id <= a.id:
				continue
			var pb: PackedVector3Array = site.cable_points(b.id)
			var reach: float = site.cable_radius(a.id) + site.cable_radius(b.id)
			for i: int in range(2, pa.size() - 2, 2):
				for k: int in range(2, pb.size() - 2):
					if Vector2(pa[i].x - pb[k].x, pa[i].z - pb[k].z).length() < reach:
						var da: Vector3 = (pa[i + 2] - pa[i - 2]).normalized()
						var db: Vector3 = (pb[k + 2] - pb[k - 2]).normalized()
						return [pa[i], da, db]
	return []
