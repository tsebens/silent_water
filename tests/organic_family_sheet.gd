class_name OrganicFamilySheet
extends Node3D
## Review sheets of the organic texture families (M28.9). One PNG per family: a sphere, a capsule and the herring (rows),
## each seen near and far at two water depths (columns), under one review light. Needs a display server.
##   xvfb-run -a godot --path . res://tests/organic_family_sheet.tscn -- <out_dir> [family ...]
## (tools/organic_family_sheet.sh wraps this.) No game, no networking.

const SURFACES_DIR: String = "res://assets/palette/textures/"
const FAMILIES: Array[String] = ["scales", "smooth_skin", "shell", "gelatinous", "porous", "fibrous", "spotted_glow", "spiny"]
const HERRING: String = "res://assets/models/organics/herring/herring.tscn"
## Viewing distances (m) the game uses for a creature this size: close inspection and a fish passing the window.
const DISTANCES_M: Array[float] = [0.4, 1.5]
const DEPTHS_M: Array[float] = [3.0, 25.0]
const SUBJECTS: Array[String] = ["sphere", "capsule", "herring"]
const TILE: Vector2i = Vector2i(320, 240)
const CAPTION: int = 22
const SWATCH: StringName = &"fish_silver"
const PATTERN: StringName = &"fish_slate"

var _cam: Camera3D
var _subject: Node3D


## The tiling and strength defaults every family surface must set.
static func surface_problems(s: RoleSurface) -> Array[String]:
	var out: Array[String] = []
	if s == null:
		out.append("does not load")
		return out
	if s.tiling <= 0.0:
		out.append("tiling is not positive")
	for pair: Array in [["detail_strength", s.detail_strength, 0.0, 1.0], ["normal_strength", s.normal_strength, 0.0, 2.0],
			["roughness_strength", s.roughness_strength, 0.0, 1.0]]:
		var v: float = pair[1]
		if v <= 0.0 or v < float(pair[2]) or v > float(pair[3]):
			out.append("%s %.2f is unset or out of range" % [pair[0], v])
	return out


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <out_dir> [family ...]")
		get_tree().quit(2)
		return
	get_window().size = TILE
	print("[sheet] renderer: %s on %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	var out_dir: String = args[0]
	var families: Array[String] = []
	for i: int in range(1, args.size()):
		families.append(args[i])
	if families.is_empty():
		families = FAMILIES.duplicate()
	DirAccess.make_dir_recursive_absolute(out_dir)
	_setup()
	var failed: bool = false
	for f: String in families:
		var s: RoleSurface = load(SURFACES_DIR + f + "/" + f + ".tres") as RoleSurface
		if s == null:
			push_error("no surface for %s" % f)
			failed = true
			continue
		var img: Image = await _family_sheet(f, s)
		var path: String = out_dir.path_join("%s.png" % f)
		img.save_png(path)
		print("SHEET ", path)
	get_tree().quit(1 if failed else 0)


func _setup() -> void:
	RenderingServer.global_shader_parameter_set(&"world_ambient", Vector3(0.12, 0.2, 0.25))
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.05, 0.06)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# The review light: one sun from above and to the side, on the world layer like the game's.
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.2
	sun.light_cull_mask = 1 << (WorldRoleMaterial.WORLD_LAYER - 1)
	add_child(sun)
	_cam = Camera3D.new()
	_cam.fov = 40.0
	_cam.near = 0.02
	add_child(_cam)
	_cam.current = true


func _material(s: RoleSurface) -> WorldRoleMaterial:
	var m: WorldRoleMaterial = WorldRoleMaterial.make(SWATCH, 0.6)
	m.surface = s
	m.pattern = PATTERN
	m.pattern_contrast = 4.0
	return m


func _build_subject(kind: String, mat: WorldRoleMaterial) -> Node3D:
	var root: Node3D = Node3D.new()
	if kind == "herring":
		var h: Node3D = (load(HERRING) as PackedScene).instantiate() as Node3D
		root.add_child(h)
		for n: Node in h.find_children("*", "MeshInstance3D", true, false):
			(n as MeshInstance3D).material_override = mat
	else:
		var mi: MeshInstance3D = MeshInstance3D.new()
		if kind == "sphere":
			var sp: SphereMesh = SphereMesh.new()
			sp.radius = 0.12
			sp.height = 0.24
			mi.mesh = _with_rest_pose(sp)
		else:
			var cp: CapsuleMesh = CapsuleMesh.new()
			cp.radius = 0.06
			cp.height = 0.3
			mi.mesh = _with_rest_pose(cp)
			mi.rotation_degrees = Vector3(90, 0, 0)
		mi.material_override = mat
		root.add_child(mi)
	WorldRoleMaterial.mark_world(root)
	return root


## A copy of a primitive mesh with its rest-pose coordinates in UV (x, y) and UV2 (z), the way cadkit writes them for
## organics; the primitive's own UVs would be read as positions.
static func _with_rest_pose(src: PrimitiveMesh) -> ArrayMesh:
	var arrays: Array = src.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = PackedVector2Array()
	var uv2: PackedVector2Array = PackedVector2Array()
	for v: Vector3 in verts:
		uv.append(Vector2(v.x, v.y))
		uv2.append(Vector2(v.z, 0.0))
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	var out: ArrayMesh = ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


func _family_sheet(family: String, s: RoleSurface) -> Image:
	var cols: int = DEPTHS_M.size() * DISTANCES_M.size()
	var sheet: Image = Image.create(TILE.x * cols, (TILE.y + CAPTION) * SUBJECTS.size(), false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.1, 0.1, 0.1))
	var mat: WorldRoleMaterial = _material(s)
	for r: int in range(SUBJECTS.size()):
		_subject = _build_subject(SUBJECTS[r], mat)
		add_child(_subject)
		var c: int = 0
		for depth: float in DEPTHS_M:
			RenderingServer.global_shader_parameter_set(&"world_depth_row", Vector4(0, 1, 0, -depth))
			for dist: float in DISTANCES_M:
				_cam.position = Vector3(dist * 0.35, dist * 0.2, dist)
				_cam.look_at(Vector3.ZERO)
				for i: int in range(4):
					await RenderingServer.frame_post_draw
				var img: Image = get_viewport().get_texture().get_image()
				img.convert(Image.FORMAT_RGB8)
				img.resize(TILE.x, TILE.y, Image.INTERPOLATE_LANCZOS)
				sheet.blit_rect(img, Rect2i(Vector2i.ZERO, TILE), Vector2i(c * TILE.x, r * (TILE.y + CAPTION) + CAPTION))
				await _caption(sheet, "%s %s  %.1f m  depth %d m" % [family, SUBJECTS[r], dist, int(depth)], Vector2i(c * TILE.x + 4, r * (TILE.y + CAPTION) + 4))
				c += 1
		_subject.queue_free()
		_subject = null
	return sheet


## Writes a tiny label with the default font into the image's caption strip.
func _caption(sheet: Image, text: String, at_px: Vector2i) -> void:
	var font: Font = ThemeDB.fallback_font
	var fs: int = 12
	var w: int = int(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x) + 4
	var vp: SubViewport = SubViewport.new()
	vp.size = Vector2i(w, CAPTION - 2)
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var lab: Label = Label.new()
	lab.text = text
	lab.add_theme_font_size_override(&"font_size", fs)
	vp.add_child(lab)
	add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var li: Image = vp.get_texture().get_image()
	li.convert(Image.FORMAT_RGB8)
	sheet.blit_rect(li, Rect2i(Vector2i.ZERO, li.get_size()), at_px - Vector2i(0, 2))
	vp.queue_free()
