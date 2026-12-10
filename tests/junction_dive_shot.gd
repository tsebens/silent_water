class_name JunctionDiveShot
extends Node
## Review sheet of the three junction sizes as a generated dive places them (#1790; needs a display, run under
## xvfb-run): one field, one trunk and one hub junction of `DiveTerrain.output(seed)`, each seen from in front.
##   godot --path . res://tests/junction_dive_shot.tscn -- [--out <png>] [--cell WxH] [--frames <n>] [--seed <n>] [--glands]
## `--glands` looks at the back of each junction instead, low, where the cables leave their glands; `--top` looks
## straight down on each junction, to see where every cable meets its gland.

var _frames: int = 8
var _glands: bool = false
var _top: bool = false


func _ready() -> void:
	var out_path: String = "res://junction_dive_shot.png"
	var cell: Vector2i = Vector2i(640, 360)
	var seed_value: int = DiveTerrain.DEFAULT_SEED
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
			"--glands":
				_glands = true
			"--top":
				_top = true
		i += 1
	get_window().size = cell
	print("[shot] renderer: %s on %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	await _run(out_path, cell, seed_value)


func _run(out_path: String, cell: Vector2i, seed_value: int) -> void:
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
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.light_energy = 1.0
	sun.rotation_degrees = Vector3(-55, 30, 0)
	add_child(sun)
	var ground: TerrainSite = TerrainSite.new()
	add_child(ground)
	ground.build(out)
	var site: NetworkSite = NetworkSite.new()
	add_child(site)
	site.build(out.network, ground)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 65.0
	cam.far = 300.0
	add_child(cam)
	# The world's sun is absorbed by depth; a lamp on the camera lights the vault for review.
	var lamp: OmniLight3D = OmniLight3D.new()
	lamp.light_energy = 1.2
	lamp.omni_range = 40.0
	cam.add_child(lamp)
	var shots: Array[Image] = []
	for size: int in [NetworkJunction.Size.FIELD, NetworkJunction.Size.TRUNK, NetworkJunction.Size.HUB]:
		var v: JunctionVault = _first_of(site, out.network, size)
		if v == null:
			print("[shot] no junction of size %d" % size)
			continue
		var reach: float = 9.0 + 4.0 * size
		var basis: Basis = v.global_transform.basis
		var eye: Vector3 = v.global_position + basis * Vector3(reach * 0.3, 2.5 + size, -reach)
		var target: Vector3 = v.global_position + Vector3(0, 1.0, 0)
		if _glands:
			# The glands are on the back (+z); look across them from behind and a little above the seabed.
			var row: Vector3 = v.global_position + basis * Vector3(0.0, 0.3, GlandTable.position_of(size, 0).z)
			eye = row + basis * Vector3(reach * 0.3, 0.9 + 0.3 * size, reach * 0.4)
			target = row
		if _top:
			eye = v.global_position + Vector3(0.0, 8.0 + 4.0 * size, 0.0)
			target = v.global_position
			cam.look_at_from_position(eye, target, basis.z)
		else:
			cam.look_at_from_position(eye, target, Vector3.UP)
		lamp.position = Vector3(0.0, 1.0, 0.0)
		cam.current = true
		for f: int in range(_frames):
			await RenderingServer.frame_post_draw
		shots.append(get_viewport().get_texture().get_image())
	var sheet: Image = Image.create(cell.x * maxi(shots.size(), 1), cell.y, false, Image.FORMAT_RGB8)
	for k: int in range(shots.size()):
		var im: Image = shots[k]
		im.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(k * cell.x, 0))
	var err: Error = sheet.save_png(out_path)
	print("[shot] wrote %s (%s)" % [out_path, error_string(err)])
	get_tree().quit(0 if err == OK else 1)


func _first_of(site: NetworkSite, rec: NetworkRecord, size: int) -> JunctionVault:
	for j: NetworkJunction in rec.junctions:
		if j.size == size:
			return site.vault(j.id)
	return null
