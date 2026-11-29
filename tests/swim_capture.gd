extends Node3D
## Renders the swim lab's herring as a review strip: one row per speed (lazy, cruising, fleeing) plus a row in a full turn,
## top-down, FRAMES steps of STEP seconds each.
##   xvfb-run -a godot --path . --rendering-driver vulkan res://tests/swim_capture.tscn -- <out.png>
## Needs a display server.

const FRAMES: int = 8
const STEP: float = 0.1
const TILE: Vector2i = Vector2i(160, 160)
const TURN_ROW_SPEED: float = 0.5
const ROWS: Array[Dictionary] = [
	{"swimmer": 0, "turn": 0.0},
	{"swimmer": 1, "turn": 0.0},
	{"swimmer": 2, "turn": 0.0},
	{"swimmer": 1, "turn": 1.0},
]


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <out.png>")
		get_tree().quit(2)
		return
	get_window().size = Vector2i(960, 540)
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.05, 0.06)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.6, 0.62)
	env.ambient_light_energy = 0.5
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var lab: SwimLab = (load("res://src/lab/swim_lab.tscn") as PackedScene).instantiate() as SwimLab
	lab.sweep_turn = false
	add_child(lab)
	lab.set_process(false)
	for s: HerringSwimmer in lab.swimmers:
		s.modifier.active = false  # posed by hand below, so frames do not depend on wall time
	var cam: Camera3D = Camera3D.new()
	add_child(cam)
	cam.current = true
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 0.3
	cam.near = 0.01
	var sheet: Image = Image.create(TILE.x * FRAMES, TILE.y * ROWS.size(), false, Image.FORMAT_RGB8)
	for r: int in range(ROWS.size()):
		var row: Dictionary = ROWS[r]
		var s: HerringSwimmer = lab.swimmers[int(row["swimmer"])]
		s.set_turn(float(row["turn"]))
		cam.position = s.global_position + Vector3(0, 0.6, 0)
		cam.look_at(s.global_position, Vector3.FORWARD)
		s.modifier.set_phase(0.0)
		for f: int in range(FRAMES):
			s.modifier.advance(STEP)
			s.modifier.pose()
			for i: int in range(4):
				await RenderingServer.frame_post_draw
			var img: Image = get_viewport().get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			img.resize(TILE.x, TILE.y, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, TILE), Vector2i(f * TILE.x, r * TILE.y))
	DirAccess.make_dir_recursive_absolute(args[0].get_base_dir())
	sheet.save_png(args[0])
	print("SHEET ", args[0])
	get_tree().quit(0)
