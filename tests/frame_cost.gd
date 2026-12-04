extends Node
## Frame cost of the interior's roles in a view (docs/palette.md, "Cost"). Needs a display (xvfb-run on a runner):
##   xvfb-run -a godot --path . res://tests/frame_cost.tscn -- [<camera>...] [--frames <n>] [--size WxH] [--interior-only]
## Cameras are the program's ids (default pilot_view and sonar_view). For each camera it draws the same view with
## `plain` (every textured role swapped for a RoleMaterial of the same swatch, roughness and metal), `before` (the
## shader as it was before #2042, tests/fixtures/textured_role_before.gdshader) and `after` (the current
## materials), and prints the mean and median ms per frame over --frames after a warm-up. Software rendering
## (llvmpipe) is a proxy for GPU cost: read the ratios, not the milliseconds.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")
const BEFORE_SHADER: Shader = preload("res://tests/fixtures/textured_role_before.gdshader")
const WARMUP: int = 10
const PARAMS: Array[StringName] = [&"albedo", &"opacity", &"roughness", &"metallic", &"specular", &"emissive", &"emission",
		&"emission_energy", &"detail_map", &"normal_map", &"roughness_map", &"worn_detail_map", &"worn_normal_map",
		&"worn_roughness_map", &"grain_scale", &"wear", &"wear_gain", &"edge_wear", &"detail_strength", &"normal_strength",
		&"roughness_strength"]

var _game: Game
var _cam: Camera3D
var _cache: Dictionary = {}


func _ready() -> void:
	var cameras: Array[String] = []
	var frames: int = 60
	var size: Vector2i = Vector2i(960, 540)
	var interior_only: bool = false
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < args.size():
		match args[i]:
			"--frames":
				frames = int(args[i + 1])
				i += 1
			"--interior-only":
				interior_only = true
			"--size":
				var p: PackedStringArray = args[i + 1].split("x")
				size = Vector2i(int(p[0]), int(p[1]))
				i += 1
			_:
				cameras.append(args[i])
		i += 1
	if cameras.is_empty():
		cameras = ["pilot_view", "sonar_view"]
	get_window().size = size
	print("[cost] renderer: ", WorldShot.renderer_label())
	DevSettings.no_creatures = true
	_game = GAME_SCENE.instantiate() as Game
	_game.async_start = false
	add_child(_game)
	_game.start_session()
	(_game.get_node("World/Apex") as ApexMonster).set_active(false)
	if interior_only:
		# The world's own cost swamps a software renderer; hide it to see the interior's materials alone.
		(_game.get_node("World") as Node3D).visible = false
	_cam = Camera3D.new()
	_game.add_child(_cam)
	var meshes: Array[MeshInstance3D] = []
	for n: Node in _game.get_node("Interior").find_children("*", "MeshInstance3D", true, false):
		meshes.append(n as MeshInstance3D)
	var ok: bool = true
	for cam: String in cameras:
		var spec: Dictionary = WorldShot.camera_spec(cam)
		if spec.is_empty():
			printerr("[cost] unknown camera ", cam)
			ok = false
			continue
		_cam.fov = float(spec["fov"])
		_cam.near = 0.02
		_cam.look_at_from_position(spec["pos"], spec["look"], Vector3.UP)
		for mode: String in ["plain", "before", "after"]:
			_apply(meshes, mode)
			var times: PackedFloat64Array = await _measure(frames)
			times.sort()
			var mean: float = 0.0
			for t: float in times:
				mean += t
			mean /= float(times.size())
			print("[cost] %-14s %-6s mean %7.2f ms  median %7.2f ms  (%d frames)" % [cam, mode, mean, times[times.size() / 2], times.size()])
	get_tree().quit(0 if ok else 1)


func _measure(frames: int) -> PackedFloat64Array:
	var out: PackedFloat64Array = PackedFloat64Array()
	for f: int in range(WARMUP + frames):
		_cam.current = true
		var t0: int = Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		if f >= WARMUP:
			out.append(float(Time.get_ticks_usec() - t0) / 1000.0)
	return out


func _apply(meshes: Array[MeshInstance3D], mode: String) -> void:
	for mi: MeshInstance3D in meshes:
		if mi.mesh == null:
			continue
		for s: int in range(mi.mesh.get_surface_count()):
			var m: Material = mi.get_active_material(s)
			if m is TexturedRoleMaterial:
				mi.set_surface_override_material(s, _variant(m as TexturedRoleMaterial, mode))


func _variant(m: TexturedRoleMaterial, mode: String) -> Material:
	if mode == "after":
		return m
	var key: String = "%s:%d" % [mode, m.get_instance_id()]
	if _cache.has(key):
		return _cache[key]
	var out: Material
	if mode == "plain":
		var p: RoleMaterial = RoleMaterial.new()
		p.swatch = m.swatch
		p.roughness = m.roughness
		p.metallic = m.metallic
		p.opacity = m.opacity
		out = p
	else:
		var b: ShaderMaterial = ShaderMaterial.new()
		b.shader = BEFORE_SHADER if m.opacity >= 1.0 else _translucent_before()
		for name: StringName in PARAMS:
			b.set_shader_parameter(name, m.get_shader_parameter(name))
		out = b
	_cache[key] = out
	return out


func _translucent_before() -> Shader:
	var sh: Shader = Shader.new()
	sh.code = BEFORE_SHADER.code.replace("// OPACITY_HOOK", "ALPHA = opacity;")
	return sh
