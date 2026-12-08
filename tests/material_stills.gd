extends Node3D
## Renders a scene to stills under a bright sky, for judging materials (needs a display server):
##   xvfb-run -a godot --path . --rendering-driver vulkan res://tests/material_stills.tscn -- <scene.tscn> <out_dir> [--mask]
## scene_shot.gd lights a scene dimly, as the sub's interior is lit; polished metal there only mirrors the dark. This
## gives the scene a procedural sky to reflect and a sun, and shoots it from four sides and from above.
## --mask also shoots each view with `show_mask` set on every ShaderMaterial that has it (the wear amount in grey).

const SIZE: Vector2i = Vector2i(1280, 960)
const AZIMUTHS_DEG: Array[float] = [35.0, 125.0, 215.0, 305.0]
const ELEVATION_DEG: float = 22.0


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <scene.tscn> <out_dir> [--mask]")
		get_tree().quit(2)
		return
	get_window().size = SIZE
	var scene: Node3D = (load(args[0]) as PackedScene).instantiate() as Node3D
	add_child(scene)
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 30.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 35.0
	add_child(cam)
	cam.current = true
	var box: AABB = _aabb(scene)
	var centre: Vector3 = box.get_center()
	var reach: float = box.size.length() * 0.5 / tan(deg_to_rad(cam.fov * 0.5)) * 1.05
	DirAccess.make_dir_recursive_absolute(args[1])
	var passes: Array[bool] = [false]
	if args.has("--mask"):
		passes.append(true)
	for mask: bool in passes:
		_show_mask(scene, mask)
		var views: Array[Vector2] = []
		for az: float in AZIMUTHS_DEG:
			views.append(Vector2(az, ELEVATION_DEG))
		views.append(Vector2(35.0, 62.0))
		for i: int in views.size():
			var az: float = deg_to_rad(views[i].x)
			var el: float = deg_to_rad(views[i].y)
			cam.position = centre + Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el)) * reach
			cam.look_at(centre, Vector3.UP)
			for _f: int in 3:
				await RenderingServer.frame_post_draw
			var img: Image = get_viewport().get_texture().get_image()
			img.save_png(args[1].path_join("%s_%d.png" % ["mask" if mask else "view", i]))
	get_tree().quit()


func _show_mask(node: Node, on: bool) -> void:
	var mesh: MeshInstance3D = node as MeshInstance3D
	if mesh != null:
		for s: int in mesh.get_surface_override_material_count():
			var mat: ShaderMaterial = mesh.get_surface_override_material(s) as ShaderMaterial
			if mat != null and mat.shader != null:
				mat.set_shader_parameter(&"show_mask", on)
	for child: Node in node.get_children():
		_show_mask(child, on)


func _aabb(node: Node) -> AABB:
	var out: AABB = AABB()
	var first: bool = true
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var vi: VisualInstance3D = n as VisualInstance3D
		if vi != null:
			var b: AABB = vi.global_transform * vi.get_aabb()
			out = b if first else out.merge(b)
			first = false
		stack.append_array(n.get_children())
	return out
