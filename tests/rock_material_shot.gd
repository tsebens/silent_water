class_name RockMaterialShot
extends Node
## Before/after sheet of the rock material (#1880; needs a display server, run under xvfb-run). Three subjects (a gravel
## field, a cobble field, one large rock) each seen from 5 m and 20 m, in one 3 x 2 PNG. No game, no networking.
##   godot --path . res://tests/rock_material_shot.tscn -- [--before] [--out <png>] [--cell WxH] [--frames <n>] [--bench <n>]
## `--before` draws the rocks with the materials the library files carry; the default draws them as a built decoration tile does.
## `--bench <n>` prints the mean frame time over n frames of the gravel field (software Vulkan timings say nothing about a GPU).

const DIR: String = "res://assets/decorations/rocks/"
const DEPTH_M: float = 25.0
const DISTANCES_M: Array[float] = [5.0, 20.0]
## Subject: [library prefix, count, spread (m), scale]. The large rock is one monolith.
const SUBJECTS: Array[Dictionary] = [
	{"id": &"rock_gravel", "prefix": "gravel", "count": 220, "spread": 14.0, "scale": 1.0},
	{"id": &"rock_cobbles", "prefix": "cobbles", "count": 70, "spread": 14.0, "scale": 1.0},
	{"id": &"rock_large", "prefix": "monoliths", "count": 1, "spread": 0.0, "scale": 1.0},
]
const SPACING_M: float = 120.0

var _frames: int = 6


func _ready() -> void:
	var before: bool = false
	var out_path: String = "res://rock_material_shot.png"
	var cell: Vector2i = Vector2i(640, 360)
	var bench: int = 0
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < args.size():
		match args[i]:
			"--before":
				before = true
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
			"--bench":
				i += 1
				bench = int(args[i])
		i += 1
	get_window().size = cell
	print("[shot] renderer: %s on %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	await _run(before, out_path, cell, bench)


func _run(before: bool, out_path: String, cell: Vector2i, bench: int) -> void:
	RenderingServer.global_shader_parameter_set(&"world_depth_row", Vector4(0, 1, 0, -DEPTH_M))
	RenderingServer.global_shader_parameter_set(&"world_ambient", Vector3(0.03, 0.06, 0.08) * 0.5)
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Palette.main().color(&"floor_mud").darkened(0.7)
	env.fog_enabled = true
	env.fog_light_color = env.background_color
	env.fog_density = 0.018
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.light_energy = 0.8
	sun.rotation_degrees = Vector3(-55, 30, 0)
	add_child(sun)
	var ground_mat: StandardMaterial3D = StandardMaterial3D.new()
	ground_mat.albedo_color = Palette.main().color(&"floor_sand").darkened(0.6)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 70.0
	cam.far = 300.0
	add_child(cam)
	var cache: Dictionary = {}
	for s: int in range(SUBJECTS.size()):
		var spec: Dictionary = SUBJECTS[s]
		var origin: Vector3 = Vector3(s * SPACING_M, 0.0, 0.0)
		var plane: MeshInstance3D = MeshInstance3D.new()
		var pm: PlaneMesh = PlaneMesh.new()
		pm.size = Vector2(100.0, 100.0)
		plane.mesh = pm
		plane.material_override = ground_mat
		plane.position = origin
		add_child(plane)
		_place(spec, origin, before, cache)
	var shots: Array[Image] = []
	var gravel_frame_ms: float = 0.0
	for d: float in DISTANCES_M:
		for s: int in range(SUBJECTS.size()):
			var origin: Vector3 = Vector3(s * SPACING_M, 0.0, 0.0)
			var big: bool = int(SUBJECTS[s]["count"]) == 1
			var target: Vector3 = origin + Vector3(0, 0.5 if not big else 1.2, 0)
			# 5 m and 20 m from the subject, looking down at it a little.
			cam.look_at_from_position(origin + Vector3(0, 1.8 + d * 0.12, d), target, Vector3.UP)
			cam.current = true
			for f: int in range(_frames):
				await RenderingServer.frame_post_draw
			shots.append(get_viewport().get_texture().get_image())
			if bench > 0 and s == 0 and d == DISTANCES_M[0]:
				var t0: int = Time.get_ticks_usec()
				for f: int in range(bench):
					await RenderingServer.frame_post_draw
				gravel_frame_ms = float(Time.get_ticks_usec() - t0) / 1000.0 / bench
				print("[shot] frame time: %.2f ms mean over %d frames (gravel, 5 m, %s)" % [gravel_frame_ms, bench, "before" if before else "after"])
	var sheet: Image = Image.create(cell.x * SUBJECTS.size(), cell.y * DISTANCES_M.size(), false, Image.FORMAT_RGB8)
	for k: int in range(shots.size()):
		var im: Image = shots[k]
		im.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i((k % SUBJECTS.size()) * cell.x, (k / SUBJECTS.size()) * cell.y))
	var err: Error = sheet.save_png(out_path)
	print("[shot] wrote %s (%s)" % [out_path, error_string(err)])
	get_tree().quit(0 if err == OK else 1)


func _place(spec: Dictionary, origin: Vector3, before: bool, cache: Dictionary) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	var count: int = int(spec["count"])
	if before:
		for k: int in range(count):
			var scene: PackedScene = load("%s%s_%02d.glb" % [DIR, spec["prefix"], k % 10]) as PackedScene
			var node: Node3D = scene.instantiate() as Node3D
			add_child(node)
			node.position = origin + _spot(rng, float(spec["spread"]))
			node.rotation.y = rng.randf() * TAU
		return
	var def: DecorationDef = null
	for d: DecorationDef in DecorationRegistry.load_dir().entries():
		if d.id == spec["id"]:
			def = d
	var list: Array[Decorator.Placed] = []
	for k: int in range(count):
		var p: Decorator.Placed = Decorator.Placed.new()
		p.def = def
		p.variant = k % maxi(def.scene_count(), 1)
		p.transform = Transform3D(Basis(Vector3.UP, rng.randf() * TAU), origin + _spot(rng, float(spec["spread"])))
		list.append(p)
	var tile: DecoratorTile = DecoratorTile.new()
	add_child(tile)
	tile.build(list, cache)


func _spot(rng: RandomNumberGenerator, spread: float) -> Vector3:
	return Vector3(rng.randf_range(-spread, spread), 0.0, rng.randf_range(-spread, spread) - spread * 0.3)
