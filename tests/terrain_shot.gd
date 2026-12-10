class_name TerrainShot
extends Node
## Renders a review shot of the terrain material over a synthetic patch (needs a display server; see tools/shot.sh, which
## runs this for cameras named `terrain_<kind>`). No game, no networking; it quits on its own.
##   godot --path . res://tests/terrain_shot.tscn -- terrain_<kind> [--before <shader.gdshader>] [--out <png>] [--size WxH] [--frames <n>]
## Kinds: mud (a mud flat), sediment (a sand plain with gravel), hard (rock and gravel), cliff (a cliff face close up under the
## headlights), reef (rock and sand in sunlight at reef depth), vent (one active vent with its plume in zone 4), ventfield
## (a cluster of vents there) and ventlib (the whole vent library in daylight). `--before` draws the patch with another shader source (the
## material's parameters are the same), for before/after sheets. `--height <m>` looks out from that many metres above the floor
## (5, 20 and 50 for the tiling sheets), `--tiling on|off` switches stochastic tiling, and `--bench <n>` prints the mean frame
## time over n frames after the shot (meaningful on a GPU only; software Vulkan timings say nothing).

const KINDS: PackedStringArray = ["mud", "sediment", "hard", "cliff", "reef"]
## The vent kinds (#1305): their sheets live with the vents, under assets/decorations/vents/review/.
const VENT_KINDS: PackedStringArray = ["vent", "ventfield", "ventlib"]
## The vent scenes the vent kinds stand on the patch (#1305): one tall active chimney, a cluster, the whole library.
const VENT_DIR: String = "res://assets/decorations/vents/"
const VENT_ONE: String = "vent_active_05"
const LIBRARY_COLUMNS: int = 5
const LIBRARY_SPACING_M: float = 14.0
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
	# Vents sit in zone 4 (150 to 200 m), lit by the sub's headlights only, on a mud flat.
	"vent": {"depth": 170.0, "sun": false, "ground": "mud", "pos": Vector3(0, 3.0, 16), "look": Vector3(0, 6.0, 0)},
	"ventfield": {"depth": 170.0, "sun": false, "ground": "mud", "pos": Vector3(0, 4.0, 34), "look": Vector3(0, 4.0, -8)},
	# The shape library with its material, lit by a sun-like key and fill so every shape reads (not the in-game light).
	"ventlib": {"depth": 4.0, "sun": true, "ground": "mud", "pos": Vector3(0, 16.0, 44), "look": Vector3(0, 3.0, -4)},
}

var _noise: FastNoiseLite = FastNoiseLite.new()


## Parsed command line; `errors` is empty when usable.
static func parse_args(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {"kind": "", "before": "", "out": "", "size": Vector2i(1280, 720), "frames": DEFAULT_FRAMES, "height": 0.0, "tiling": true, "bench": 0, "errors": [] as Array[String]}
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
				"--height":
					if not val.is_valid_float() or float(val) <= 0.0:
						errors.append("--height must be a positive number of metres, got '%s'" % val)
					else:
						out["height"] = float(val)
				"--tiling":
					if val != "on" and val != "off":
						errors.append("--tiling must be on or off, got '%s'" % val)
					else:
						out["tiling"] = val == "on"
				"--bench":
					out["bench"] = maxi(int(val), 0)
				_:
					errors.append("unknown option %s" % a)
		elif a.begins_with("terrain_"):
			var kind: String = a.trim_prefix("terrain_")
			if KINDS.has(kind) or VENT_KINDS.has(kind):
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


## Stands the kind's vent scenes on the patch.
func _place_vents(kind: String) -> void:
	var names: Array[String] = []
	var spots: Array[Vector3] = []
	match kind:
		"vent":
			names.append(VENT_ONE)
			spots.append(Vector3.ZERO)
		"ventfield":
			for spec: Array in [["vent_active_05", -11.0, -4.0], ["vent_active_02", 0.0, -14.0], ["vent_active_07", 12.0, -2.0], ["vent_active_00", 5.0, 6.0], ["vent_dead_03", -6.0, 8.0], ["vent_dead_01", 18.0, 10.0], ["vent_mound_02", -18.0, 4.0], ["vent_mound_04", 8.0, -26.0], ["vent_dead_05", -14.0, -20.0]]:
				names.append(spec[0] as String)
				spots.append(Vector3(float(spec[1]), 0.0, float(spec[2])))
		_:
			var files: PackedStringArray = DirAccess.get_files_at(VENT_DIR)
			var i: int = 0
			for f: String in files:
				if f.ends_with(".tscn"):
					names.append(f.get_basename())
					spots.append(Vector3((i % LIBRARY_COLUMNS - (LIBRARY_COLUMNS - 1) * 0.5) * LIBRARY_SPACING_M, 0.0, (i / LIBRARY_COLUMNS) * -LIBRARY_SPACING_M * 0.7))
					i += 1
	for i: int in range(names.size()):
		var node: Node3D = (load(VENT_DIR + names[i] + ".tscn") as PackedScene).instantiate() as Node3D
		add_child(node)
		node.position = spots[i]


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


## A shader from before the texture array (#2332) reads each layer's files through its own samplers: bind those it declares.
static func bind_layer_files(mat: ShaderMaterial) -> void:
	var declared: Dictionary = {}
	for u: Dictionary in mat.shader.get_shader_uniform_list():
		declared[String(u["name"])] = true
	for i: int in TerrainMaterial.LAYERS.size():
		var stem: String = TerrainMaterial.TEXTURE_STEMS[i]
		for kind: String in ["detail", "normal", "roughness"]:
			var param: String = "%s_%s" % [kind, TerrainMaterial.LAYERS[i]]
			var path: String = "%s%s/%s_%s.png" % [TerrainMaterial.TEXTURE_DIR, stem, stem, kind]
			if declared.has(param) and ResourceLoader.exists(path):
				mat.set_shader_parameter(StringName(param), load(path))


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
	var ground: String = String(setup.get("ground", kind))
	var mat: TerrainMaterial = TerrainMaterial.make()
	if String(cfg["before"]) != "":
		var sh: Shader = Shader.new()
		sh.code = FileAccess.get_file_as_string(String(cfg["before"]))
		mat.shader = sh
		bind_layer_files(mat)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = build_mesh(ground)
	mi.material_override = mat
	add_child(mi)
	var pos: Vector3 = setup["pos"]
	var look: Vector3 = setup["look"]
	var height_m: float = float(cfg["height"])
	if height_m > 0.0:
		# Out over the patch from `height_m` above the floor, looking forward and down as far as the standard shot does.
		pos = Vector3(0, height_m, 6)
		look = Vector3(0, 0, -8 - height_m * 0.5)
	mat.stochastic_tiling = bool(cfg["tiling"])
	if kind.begins_with("vent"):
		_place_vents(kind)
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
	var bench: int = int(cfg["bench"])
	if bench > 0:
		var t0: int = Time.get_ticks_usec()
		for i: int in range(bench):
			await RenderingServer.frame_post_draw
		print("[shot] frame time: %.2f ms mean over %d frames (tiling %s)" % [float(Time.get_ticks_usec() - t0) / 1000.0 / bench, bench, "on" if bool(cfg["tiling"]) else "off"])
	var out_path: String = String(cfg["out"])
	if out_path == "":
		out_path = "res://terrain_shot.png"
	var err: Error = img.save_png(out_path)
	print("[shot] wrote %s (%s)" % [out_path, error_string(err)])
	get_tree().quit(0 if err == OK else 1)
