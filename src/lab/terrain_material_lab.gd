class_name TerrainMaterialLab
extends Node3D
## Lab scene for the sea floor's material (#2329): one strip of ground in lanes, each a layer or a mix of two, drawn with
## the game's [TerrainMaterial], to judge and tune the look. Run it (F6); it is single-player and not reachable from a session.
##   1-7      stand in front of a lane ([constant LANES])
##   V        next view: diver (1.7 m), sub low (5 m), sub high (20 m)
##   L        next light: lamp on the camera at depth, sun in the shallows, side lamp at depth (a lamp off to one side,
##            as a diver sees ground lit by the sub: it shows each layer's sheen)
##   T        stochastic tiling on / off
##   mouse, W A S D Q E   fly (see fly_camera.gd); 1-7 and V put the camera back
## `-- --sheet <png> [--light lamp|sun|side]` writes a contact sheet (a row per lane, a column per view) and quits; see
## tools/terrain_material_sheet.sh. `-- --shot <png> [--lane <1-7>] [--view <1-3>] [--light lamp|sun|side]` writes that one
## view at the window's size and quits.

const FLY_CAMERA: Script = preload("res://src/lab/fly_camera.gd")
## Lane names, left to right. A mix lane names its two layers.
const LANES: PackedStringArray = ["mud", "mud to sand", "sand", "sand and gravel", "gravel", "gravel and rock", "rock"]
const LANE_WIDTH_M: float = 20.0
## Lanes fade into their neighbours over this width at each border.
const LANE_BLEND_M: float = 3.0
## Ground beyond the outer lanes (more of the same), so an outer lane's view has no edge in it.
const MARGIN_M: float = 60.0
## The strip runs from z = NEAR_M (behind the camera) to z = -FAR_M.
const NEAR_M: float = 12.0
const FAR_M: float = 140.0
const STEP_M: float = 0.5
const VIEW_NAMES: PackedStringArray = ["diver 1.7 m", "sub 5 m", "sub 20 m"]
const VIEW_HEIGHTS_M: PackedFloat32Array = [1.7, 5.0, 20.0]
const LAMP: int = 0
const SUN: int = 1
const SIDE: int = 2
const LIGHT_NAMES: PackedStringArray = ["lamp", "sun", "side"]
## Depth (m) of the floor under each light: the lamps work where no sun reaches, the sun in the shallows.
const LIGHT_DEPTHS_M: PackedFloat32Array = [120.0, 15.0, 120.0]
## The side lamp stands this far to the left of the camera and above the ground, aimed at the ground ahead of the camera.
const SIDE_OFFSET_M: Vector3 = Vector3(-7.0, 2.5, -3.0)
const SIDE_AIM_AHEAD_M: float = 6.0
const SHEET_CELL: Vector2i = Vector2i(640, 360)
const SHEET_FRAMES: int = 4

var material: TerrainMaterial
var camera: Camera3D
var sun: DirectionalLight3D
var lamp: SpotLight3D
var side_lamp: SpotLight3D
var legend: Label
var lane: int = 0
var view: int = 0
var light: int = LAMP
## When true the lab reads no keys and no command line; tests drive it.
var scripted: bool = false
## The biomes' ripple strength the strip is drawn with (vertex alpha, #2333); 1 is as the texture has them.
var ripple: float = 1.0

var _noise: FastNoiseLite = FastNoiseLite.new()


## Centre x of a lane.
static func lane_x(index: int) -> float:
	return (index - (LANES.size() - 1) * 0.5) * LANE_WIDTH_M


## A lane's own five layer weights ([TerrainLayerWeights] order) at a point: [param across] is 0..1 over the lane's
## width, [param patch] a 0..1 noise value that makes the patchy mixes.
static func lane_weights(index: int, across: float, patch: float) -> PackedFloat32Array:
	var w: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0])
	var spot: float = smoothstep(0.3, 0.7, patch)
	match index:
		0:
			w[TerrainLayerWeights.MUD] = 1.0
		1:
			w[TerrainLayerWeights.MUD] = 1.0 - across
			w[TerrainLayerWeights.SAND] = across
		2:
			w[TerrainLayerWeights.SAND] = 1.0
		3:
			w[TerrainLayerWeights.SAND] = 1.0 - spot
			w[TerrainLayerWeights.GRAVEL] = spot
		4:
			w[TerrainLayerWeights.GRAVEL] = 1.0
		5:
			w[TerrainLayerWeights.GRAVEL] = 1.0 - spot
			w[TerrainLayerWeights.ROCK] = spot
		_:
			w[TerrainLayerWeights.ROCK] = 1.0
	return w


## The five normalised layer weights at world x: the lane's, faded into its neighbour's near a border.
static func weights_at(x: float, patch: float) -> PackedFloat32Array:
	var u: float = x / LANE_WIDTH_M + LANES.size() * 0.5
	var index: int = clampi(floori(u), 0, LANES.size() - 1)
	var across: float = clampf(u - index, 0.0, 1.0)
	var w: PackedFloat32Array = lane_weights(index, across, patch)
	var edge: float = LANE_BLEND_M * 0.5 / LANE_WIDTH_M
	var other: int = index
	var t: float = 0.0
	if across < edge and index > 0:
		other = index - 1
		t = 0.5 * (1.0 - across / edge)
	elif across > 1.0 - edge and index < LANES.size() - 1:
		other = index + 1
		t = 0.5 * (1.0 - (1.0 - across) / edge)
	if other != index:
		var o: PackedFloat32Array = lane_weights(other, 1.0 if other < index else 0.0, patch)
		for i: int in range(TerrainLayerWeights.COUNT):
			w[i] = lerpf(w[i], o[i], t)
	return TerrainLayerWeights.normalise(w)


## Height of the lab's ground: long, low swells, so grazing light has form to show.
func height(x: float, z: float) -> float:
	return _noise.get_noise_2d(x, z) * 0.35 + _noise.get_noise_2d(x * 4.0 + 90.0, z * 4.0) * 0.04


func _ready() -> void:
	_noise.seed = 11
	_noise.frequency = 0.03
	_build_environment()
	if not scripted:
		ripple = float(parse_args(OS.get_cmdline_user_args())["ripple"])
	material = TerrainMaterial.make()
	var ground: MeshInstance3D = MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = build_mesh()
	ground.material_override = material
	add_child(ground)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 70.0
	camera.near = 0.05
	camera.far = 300.0
	if not scripted:
		camera.set_script(FLY_CAMERA)
	add_child(camera)
	lamp = SpotLight3D.new()
	lamp.name = "Lamp"
	lamp.light_energy = 3.0
	lamp.spot_range = 40.0
	lamp.spot_angle = 38.0
	lamp.position = Vector3(0.25, 0.1, 0.0)
	camera.add_child(lamp)
	side_lamp = SpotLight3D.new()
	side_lamp.name = "SideLamp"
	side_lamp.light_energy = 4.0
	side_lamp.spot_range = 40.0
	side_lamp.spot_angle = 45.0
	add_child(side_lamp)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_energy = 0.8
	sun.rotation_degrees = Vector3(-55.0, 30.0, 0.0)
	add_child(sun)
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	legend = Label.new()
	legend.position = Vector2(12.0, 8.0)
	layer.add_child(legend)
	set_light(light)
	place_camera()
	camera.make_current()
	if scripted:
		return
	var cfg: Dictionary = parse_args(OS.get_cmdline_user_args())
	if String(cfg["out"]) != "":
		_write_sheet(String(cfg["out"]), int(cfg["light"]))
	elif String(cfg["shot"]) != "":
		_write_shot(cfg)


## `--sheet <png>`, `--shot <png>`, `--lane <1-7>`, `--view <1-3>`, `--light lamp|sun|side` and `--ripple <0-1>` (the
## biomes' ripple strength over the whole strip) from the user arguments;
## `out` (the sheet) and `shot` are empty when not asked for. Lane and view come back 0-based.
static func parse_args(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {"out": "", "shot": "", "lane": 0, "view": 0, "light": LAMP, "ripple": 1.0}
	for i: int in range(args.size() - 1):
		if args[i] == "--sheet":
			out["out"] = args[i + 1]
		elif args[i] == "--shot":
			out["shot"] = args[i + 1]
		elif args[i] == "--lane":
			out["lane"] = clampi(int(args[i + 1]) - 1, 0, LANES.size() - 1)
		elif args[i] == "--view":
			out["view"] = clampi(int(args[i + 1]) - 1, 0, VIEW_NAMES.size() - 1)
		elif args[i] == "--light":
			out["light"] = maxi(LIGHT_NAMES.find(args[i + 1]), 0)
		elif args[i] == "--ripple":
			out["ripple"] = clampf(float(args[i + 1]), 0.0, 1.0)
	return out


func _build_environment() -> void:
	var pal: Palette = Palette.main()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = pal.color(&"env_abyss")
	env.fog_enabled = true
	env.fog_light_color = pal.color(&"env_abyss")
	env.fog_density = 0.018
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var deep: Color = pal.color(&"env_deep")
	RenderingServer.global_shader_parameter_set(&"world_ambient", Vector3(deep.r, deep.g, deep.b) * 0.1)


func build_mesh() -> ArrayMesh:
	var half: float = LANES.size() * LANE_WIDTH_M * 0.5 + MARGIN_M
	var cols: int = int(2.0 * half / STEP_M) + 1
	var rows: int = int((NEAR_M + FAR_M) / STEP_M) + 1
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var layers: PackedFloat32Array = PackedFloat32Array()
	for j: int in range(rows):
		for i: int in range(cols):
			var x: float = -half + i * STEP_M
			var z: float = NEAR_M - j * STEP_M
			var e: float = 0.25
			verts.append(Vector3(x, height(x, z), z))
			normals.append(Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized())
			layers.append_array(weights_at(x, _noise.get_noise_2d(x * 2.5 + 300.0, z * 2.5) * 0.5 + 0.5))
	var indices: PackedInt32Array = PackedInt32Array()
	for j: int in range(rows - 1):
		for i: int in range(cols - 1):
			var k: int = j * cols + i
			indices.append_array(PackedInt32Array([k, k + cols, k + 1, k + 1, k + cols, k + cols + 1]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_CUSTOM0] = TerrainLayerWeights.pack_all(layers, cols * rows)
	if ripple < 1.0:
		var colors: PackedColorArray = PackedColorArray()
		colors.resize(cols * rows)
		var c: Color = Color.WHITE
		c.a = ripple
		colors.fill(c)
		arrays[Mesh.ARRAY_COLOR] = colors
	var m: ArrayMesh = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, TerrainTile.CUSTOM_FLAGS)
	return m


## Stands the camera in front of the current lane at the current view's height, looking out along it.
func place_camera() -> void:
	var x: float = lane_x(lane)
	var h: float = VIEW_HEIGHTS_M[view]
	camera.look_at_from_position(Vector3(x, height(x, 4.0) + h, 4.0), Vector3(x, 0.0, -8.0 - h * 1.5), Vector3.UP)
	var foot: Vector3 = Vector3(x, height(x, 4.0), 4.0)
	side_lamp.look_at_from_position(foot + SIDE_OFFSET_M, foot + Vector3(0.0, 0.0, -SIDE_AIM_AHEAD_M), Vector3.UP)
	if not scripted:
		# The fly camera keeps its own yaw and pitch.
		camera.set(&"_yaw", camera.rotation_degrees.y)
		camera.set(&"_pitch", camera.rotation_degrees.x)
	_update_legend()


func set_lane(index: int) -> void:
	lane = clampi(index, 0, LANES.size() - 1)
	place_camera()


func set_view(index: int) -> void:
	view = posmod(index, VIEW_NAMES.size())
	place_camera()


## The lamp (on the camera, at depth) or the sun (in the shallows). Sets the floor's depth for the water's absorption.
func set_light(which: int) -> void:
	light = which
	sun.visible = light == SUN
	lamp.visible = light == LAMP
	side_lamp.visible = light == SIDE
	RenderingServer.global_shader_parameter_set(&"world_depth_row", Vector4(0.0, 1.0, 0.0, -LIGHT_DEPTHS_M[light]))
	_update_legend()


func _update_legend() -> void:
	legend.text = "%s  ·  %s  ·  %s at %d m%s" % [LANES[lane], VIEW_NAMES[view], LIGHT_NAMES[light],
		int(LIGHT_DEPTHS_M[light]), "" if material.stochastic_tiling else "  ·  tiling off"]


func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if scripted or key == null or not key.pressed or key.echo:
		return
	if key.keycode >= KEY_1 and key.keycode < KEY_1 + LANES.size():
		set_lane(key.keycode - KEY_1)
		return
	match key.keycode:
		KEY_V:
			set_view(view + 1)
		KEY_L:
			set_light((light + 1) % LIGHT_NAMES.size())
		KEY_T:
			material.stochastic_tiling = not material.stochastic_tiling
			_update_legend()


func _write_shot(cfg: Dictionary) -> void:
	set_light(int(cfg["light"]))
	lane = int(cfg["lane"])
	set_view(int(cfg["view"]))
	for i: int in range(SHEET_FRAMES):
		await RenderingServer.frame_post_draw
	var err: Error = get_viewport().get_texture().get_image().save_png(String(cfg["shot"]))
	print("[lab] wrote %s (%s)" % [String(cfg["shot"]), error_string(err)])
	get_tree().quit(0 if err == OK else 1)


func _write_sheet(path: String, which: int) -> void:
	get_window().size = SHEET_CELL
	set_light(which)
	var sheet: Image = Image.create(SHEET_CELL.x * VIEW_NAMES.size(), SHEET_CELL.y * LANES.size(), false, Image.FORMAT_RGB8)
	for row: int in range(LANES.size()):
		for col: int in range(VIEW_NAMES.size()):
			lane = row
			set_view(col)
			for i: int in range(SHEET_FRAMES):
				await RenderingServer.frame_post_draw
			var cell: Image = get_viewport().get_texture().get_image()
			cell.convert(Image.FORMAT_RGB8)
			if cell.get_size() != SHEET_CELL:
				cell.resize(SHEET_CELL.x, SHEET_CELL.y)
			sheet.blit_rect(cell, Rect2i(Vector2i.ZERO, SHEET_CELL), Vector2i(col * SHEET_CELL.x, row * SHEET_CELL.y))
	var err: Error = sheet.save_png(path)
	print("[lab] wrote %s (%s)" % [path, error_string(err)])
	get_tree().quit(0 if err == OK else 1)
