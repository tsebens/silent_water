class_name TerrainShot
extends Node
## Renders a review shot of the terrain material over a synthetic patch (needs a display server; see tools/shot.sh, which
## runs this for cameras named `terrain_<kind>`). No game, no networking; it quits on its own.
##   godot --path . res://tests/terrain_shot.tscn -- terrain_<kind> [--before <shader.gdshader>] [--out <png>] [--size WxH] [--frames <n>]
## Kinds: mud (a mud flat), sediment (a sand plain with gravel), hard (rock and gravel), cliff (a cliff face close up under the
## headlights), reef (rock and sand in sunlight at reef depth). `--before` draws the patch with another shader source (the
## material's parameters are the same), for before/after sheets.

const KINDS: PackedStringArray = ["mud", "sediment", "hard", "cliff", "reef"]
const SIZE_M: float = 160.0
const STEP_M: float = 1.0
const DEFAULT_FRAMES: int = 6
## Depth (m) of the patch's floor and whether the sun or the headlights light it, per kind.
const SETUP: Dictionary = {
	"mud": {"depth": 40.0, "sun": true, "pos": Vector3(0, 1.6, 6), "look": Vector3(0, -0.5, -8)},
	"sediment": {"depth": 30.0, "sun": true, "pos": Vector3(0, 1.8, 6), "look": Vector3(0, -0.3, -8)},
	"hard": {"depth": 25.0, "sun": true, "pos": Vector3(0, 2.0, 6), "look": Vector3(0, -0.6, -8)},
	"cliff": {"depth": 80.0, "sun": false, "pos": Vector3(-5.0, 2.5, 0), "look": Vector3(3.0, 3.0, 0)},
	"reef": {"depth": 12.0, "sun": true, "pos": Vector3(0, 2.4, 8), "look": Vector3(0, 0.0, -12)},
}

var _noise: FastNoiseLite = FastNoiseLite.new()


## Parsed command line; `errors` is empty when usable.
static func parse_args(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {"kind": "", "before": "", "out": "", "size": Vector2i(1280, 720), "frames": DEFAULT_FRAMES, "errors": [] as Array[String]}
	var errors: Array[String] = out["errors"]
	var i: int = 0
	while i < args.size():
		var a: String = args[i]
		if a.begins_with("--") and i + 1 < args.size():
			var val: String = args[i + 1]
			i += 1
			match a:
				"--before":
					out["before"] = val
				"--out":
					out["out"] = val
				"--size":
					var p: PackedStringArray = val.to_lower().split("x")
					if p.size() != 2 or not p[0].is_valid_int() or not p[1].is_valid_int():
						errors.append("--size must be WxH, got '%s'" % val)
					else:
						out["size"] = Vector2i(int(p[0]), int(p[1]))
				"--frames":
					out["frames"] = maxi(int(val), 1)
				_:
					errors.append("unknown option %s" % a)
		elif a.begins_with("terrain_"):
			var kind: String = a.trim_prefix("terrain_")
			if KINDS.has(kind):
				out["kind"] = kind
			else:
				errors.append("unknown terrain kind '%s' (%s)" % [kind, ", ".join(KINDS)])
		else:
			errors.append("unexpected argument '%s'" % a)
		i += 1
	if String(out["kind"]) == "" and errors.is_empty():
		errors.append("a terrain_<kind> camera is required")
	return out


## True for a camera name this scene draws.
static func is_terrain_camera(name: String) -> bool:
	return name.begins_with("terrain_")


## Height of the synthetic ground at (x, z) for a kind.
func height(kind: String, x: float, z: float) -> float:
	var n: float = _noise.get_noise_2d(x, z)
	match kind:
		"mud":
			return n * 0.25
		"sediment":
			return n * 0.5 + sin(x * 0.7) * 0.05
		"hard":
			return n * 2.0 + _noise.get_noise_2d(x * 3.0, z * 3.0) * 0.4
		"cliff":
			# A wall rising about 7 m across x = 0 over two metres, rough, with flat ground either side.
			return 7.0 * smoothstep(-1.0, 1.2, x + n * 1.5) + _noise.get_noise_2d(x * 4.0, z * 4.0) * 0.25
		_:
			return n * 1.6 + _noise.get_noise_2d(x * 2.0, z * 2.0) * 0.5
	return 0.0


## The five layer weights for a kind from the ground's normal and position.
func weights(kind: String, ny: float, x: float, z: float) -> PackedFloat32Array:
	var n: float = _noise.get_noise_2d(x * 0.8 + 50.0, z * 0.8) * 0.5 + 0.5
	match kind:
		"mud":
			return TerrainLayerWeights.from_fields(0.0, 0.0, 1.0, 0.0, 1.0 + n * 3.0)
		"sediment":
			return TerrainLayerWeights.from_fields(0.0, smoothstep(0.55, 0.8, n) * 0.5, 1.0, 0.0, n * 0.8)
		"hard":
			return TerrainLayerWeights.from_fields(0.8, smoothstep(0.4, 0.7, n), 0.3, 0.0, 0.0)
		"cliff":
			var steep: float = smoothstep(0.85, 0.5, ny)
			return TerrainLayerWeights.from_fields(maxf(steep, 0.2), 0.0, 1.0 - steep, steep, 0.2)
		_:
			return TerrainLayerWeights.from_fields(0.6, smoothstep(0.5, 0.8, n) * 0.4, 0.7, 0.0, 0.0)


func build_mesh(kind: String) -> ArrayMesh:
	var n: int = int(SIZE_M / STEP_M) + 1
	var half: float = SIZE_M * 0.5
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var layers: PackedFloat32Array = PackedFloat32Array()
	for j: int in range(n):
		for i: int in range(n):
			var x: float = -half + i * STEP_M
			var z: float = -half + j * STEP_M
			var e: float = 0.25
			var nrm: Vector3 = Vector3(height(kind, x - e, z) - height(kind, x + e, z), 2.0 * e, height(kind, x, z - e) - height(kind, x, z + e)).normalized()
			verts.append(Vector3(x, height(kind, x, z), z))
			normals.append(nrm)
			layers.append_array(weights(kind, nrm.y, x, z))
	var indices: PackedInt32Array = PackedInt32Array()
	for j: int in range(n - 1):
		for i: int in range(n - 1):
			var k: int = j * n + i
			indices.append_array(PackedInt32Array([k, k + 1, k + n, k + 1, k + n + 1, k + n]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_CUSTOM0] = TerrainLayerWeights.pack_all(layers, n * n)
	var m: ArrayMesh = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, TerrainTile.CUSTOM_FLAGS)
	return m


func _ready() -> void:
	var cfg: Dictionary = parse_args(OS.get_cmdline_user_args())
	var errors: Array[String] = cfg["errors"]
	if not errors.is_empty():
		for e: String in errors:
			printerr("[shot] " + e)
		get_tree().quit(2)
		return
	var size: Vector2i = cfg["size"]
	get_window().size = size
	print("[shot] renderer: %s on %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	_run(cfg)


func _run(cfg: Dictionary) -> void:
	var kind: String = String(cfg["kind"])
	var setup: Dictionary = SETUP[kind]
	_noise.seed = 7
	_noise.frequency = 0.04
	var depth: float = float(setup["depth"])
	# Floor y = 0 is `depth` metres down; the shaders read the world height row and ambient from these globals.
	RenderingServer.global_shader_parameter_set(&"world_depth_row", Vector4(0, 1, 0, -depth))
	RenderingServer.global_shader_parameter_set(&"world_ambient", Vector3(0.03, 0.06, 0.08) * 0.5)
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.08, 0.12)
	env.fog_enabled = true
	env.fog_light_color = Color(0.03, 0.12, 0.17)
	env.fog_density = 0.018
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var mat: TerrainMaterial = TerrainMaterial.make()
	if String(cfg["before"]) != "":
		var sh: Shader = Shader.new()
		sh.code = FileAccess.get_file_as_string(String(cfg["before"]))
		mat.shader = sh
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = build_mesh(kind)
	mi.material_override = mat
	add_child(mi)
	var pos: Vector3 = setup["pos"]
	var look: Vector3 = setup["look"]
	if kind == "cliff":
		pos.y += 0.0
	var cam: Camera3D = Camera3D.new()
	cam.fov = 70.0
	cam.near = 0.05
	cam.far = 300.0
	add_child(cam)
	cam.look_at_from_position(pos, look, Vector3.UP)
	if bool(setup["sun"]):
		var sun: DirectionalLight3D = DirectionalLight3D.new()
		sun.light_energy = 0.8
		sun.rotation_degrees = Vector3(-55, 30, 0)
		add_child(sun)
	else:
		for side: float in [-0.35, 0.35]:
			var lamp: SpotLight3D = SpotLight3D.new()
			lamp.light_energy = 2.0
			lamp.spot_range = 40.0
			lamp.spot_angle = 50.0
			add_child(lamp)
			lamp.look_at_from_position(pos + Vector3(0, 0, side), look, Vector3.UP)
	cam.current = true
	for i: int in range(int(cfg["frames"])):
		await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var out_path: String = String(cfg["out"])
	if out_path == "":
		out_path = "res://terrain_shot.png"
	var err: Error = img.save_png(out_path)
	print("[shot] wrote %s (%s)" % [out_path, error_string(err)])
	get_tree().quit(0 if err == OK else 1)
