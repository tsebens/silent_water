extends Node
## Review shots of the look-dev scene (needs a display server):
##   xvfb-run -a godot --path . --resolution 1600x900 res://tests/look_dev_shot.tscn -- <out_prefix>
## Writes <prefix>_cabin.png, <prefix>_stealth.png and <prefix>_work.png.

const SCENE: PackedScene = preload("res://assets/palette/lookdev/look_dev.tscn")
const NAMES: PackedStringArray = ["cabin", "stealth", "work"]
const FRAMES: int = 8

func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("usage: -- <out_prefix>")
		get_tree().quit(2)
		return
	var lab: LookDev = SCENE.instantiate() as LookDev
	add_child(lab)
	var cam: Camera3D = Camera3D.new()
	lab.add_child(cam)
	cam.far = 100.0
	var rows: int = (LookDev.interior_roles().size() + LookDev.COLUMNS - 1) / LookDev.COLUMNS
	var cx: float = LookDev.COLUMNS * LookDev.PITCH.x * 0.5
	var cy: float = -(rows + 1) * LookDev.PITCH.y * 0.5
	cam.fov = 50.0
	cam.position = Vector3(cx - 0.4, cy, 11.0)
	cam.look_at(Vector3(cx - 0.4, cy, 0.0))
	cam.current = true
	var ok: bool = true
	for i: int in NAMES.size():
		lab.set_preset(i)
		for f: int in FRAMES:
			await RenderingServer.frame_post_draw
		var path: String = "%s_%s.png" % [args[0], NAMES[i]]
		var err: Error = get_viewport().get_texture().get_image().save_png(path)
		print("[shot] wrote %s (%s)" % [path, error_string(err)])
		ok = ok and err == OK
	get_tree().quit(0 if ok else 1)
