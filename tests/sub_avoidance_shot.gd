extends Node3D
## Renders tests/sub_avoidance_demo.tscn from above at fixed moments: the school scattering as the sub passes and the
## shark approaching and leaving. Time is stepped by hand, so frames do not depend on wall time.
##   xvfb-run -a godot --path . --rendering-driver vulkan res://tests/sub_avoidance_shot.tscn -- [out_dir]
## Writes docs/shots/sub_avoidance/frame_<seconds>.png by default. Needs a display server.

const OUT_DIR: String = "res://docs/shots/sub_avoidance"
const MOMENTS: Array[float] = [4.0, 8.0, 11.0, 14.0, 17.0, 21.0]
const STEP: float = 1.0 / 30.0
const SIZE: Vector2i = Vector2i(960, 540)


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var out_dir: String = args[0] if not args.is_empty() else ProjectSettings.globalize_path(OUT_DIR)
	get_window().size = SIZE
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Palette.main().color(&"env_deep")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Palette.main().color(&"env_teal")
	env.ambient_light_energy = 3.0
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-80.0, -30.0, 0.0)
	add_child(sun)
	var demo: SubAvoidanceDemo = (load("res://tests/sub_avoidance_demo.tscn") as PackedScene).instantiate() as SubAvoidanceDemo
	demo.auto_run = false
	add_child(demo)
	var cam: Camera3D = demo.get_node("Camera3D") as Camera3D
	cam.size = 45.0
	DirAccess.make_dir_recursive_absolute(out_dir)
	for m: float in MOMENTS:
		while demo.elapsed < m:
			demo.advance(STEP)
		cam.position = Vector3(demo.sub_position_at(m).x * 0.5, 70.0, 0.0)
		for i: int in range(4):
			await RenderingServer.frame_post_draw
		var img: Image = get_viewport().get_texture().get_image()
		var path: String = "%s/frame_%02ds.png" % [out_dir, int(m)]
		img.save_png(path)
		print("FRAME ", path)
	get_tree().quit(0)
