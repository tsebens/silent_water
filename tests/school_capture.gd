extends Node3D
## Renders the school lab as a review sheet: a row from the side and a row from above, at several
## moments in a lap. The school is stepped by hand, so the frames do not depend on wall time.
##   xvfb-run -a godot --path . --rendering-driver vulkan res://tests/school_capture.tscn -- <out.png>
## Needs a display server.

const MOMENTS: Array[float] = [8.0, 22.0, 36.0, 50.0]
const TILE: Vector2i = Vector2i(600, 338)
const VIEW_HEIGHT: float = 5.0


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <out.png>")
		get_tree().quit(2)
		return
	get_window().size = Vector2i(960, 540)
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Palette.main().color(&"env_deep")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Palette.main().color(&"env_teal")
	env.ambient_light_energy = 3.0
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var lab: SchoolLab = (load("res://src/lab/school_lab.tscn") as PackedScene).instantiate() as SchoolLab
	add_child(lab)
	lab.set_process(false)
	lab.school.set_process(false)
	lab.panel.get_parent().visible = false
	var cam: Camera3D = lab.get_node("Camera3D") as Camera3D
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = VIEW_HEIGHT
	cam.far = 400.0
	var dt: float = 1.0 / SchoolSim.STEP_HZ
	var sheet: Image = Image.create(TILE.x * MOMENTS.size(), TILE.y * 2, false, Image.FORMAT_RGB8)
	var clock: float = 0.0
	for c: int in range(MOMENTS.size()):
		while clock < MOMENTS[c]:
			lab.school.step_once()
			clock += dt
		lab.school._present(1.0)
		lab._update_marker()
		var centre: Vector3 = _centroid(lab.school)
		for r: int in range(2):
			if r == 0:  # side: looking along the tangent's perpendicular, level
				cam.position = centre + Vector3(0.0, 0.0, 40.0)
				cam.look_at(centre, Vector3.UP)
			else:  # above
				cam.position = centre + Vector3(0.0, 40.0, 0.0)
				cam.look_at(centre, Vector3.FORWARD)
			for i: int in range(4):
				await RenderingServer.frame_post_draw
			var img: Image = get_viewport().get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			img.resize(TILE.x, TILE.y, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, TILE), Vector2i(c * TILE.x, r * TILE.y))
	DirAccess.make_dir_recursive_absolute(args[0].get_base_dir())
	sheet.save_png(args[0])
	print("SHEET ", args[0])
	get_tree().quit(0)


func _centroid(school: School) -> Vector3:
	var sum: Vector3 = Vector3.ZERO
	for p: Vector3 in school.state.positions:
		sum += p
	return sum / float(school.state.count())
