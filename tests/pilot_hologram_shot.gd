extends Node
## Review sheets of the pilot's hologram (needs a display server):
##   xvfb-run -a godot --path . --resolution 960x540 res://tests/pilot_hologram_shot.tscn -- <out_dir> [depth_m]
## Writes seat_on.png, seat_off.png, behind_on.png and behind_off.png: the view from the pilot's seat and from
## behind it, with the hologram on and off, the sub held at depth_m (default 120).

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")
const FRAMES: int = 25
const QUIT_GRACE_S: float = 5.0
## Behind the seat: back and up from the pilot's eye (interior frame; the stern is +z).
const BEHIND_OFFSET: Vector3 = Vector3(0.0, 0.25, 0.9)
const LOOK_DOWN: Vector3 = Vector3(0.0, -0.45, -1.0)

var _game: Game
var _cam: Camera3D
var _depth: float = 120.0


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("usage: -- <out_dir> [depth_m]")
		get_tree().quit(2)
		return
	if args.size() > 1 and args[1].is_valid_float():
		_depth = float(args[1])
	DirAccess.make_dir_recursive_absolute(args[0])
	DevSettings.no_creatures = true
	_game = GAME_SCENE.instantiate() as Game
	# Build the terrain on this thread: a rendered run would otherwise capture the loading screen (#1808).
	_game.async_start = false
	add_child(_game)
	_game.start_session()
	(_game.get_node("World/Apex") as ApexMonster).set_active(false)
	var interior: Node3D = _game.get_node("Interior") as Node3D
	_cam = Camera3D.new()
	interior.add_child(_cam)
	_cam.near = 0.02
	_cam.fov = 75.0
	var holo: PilotHologram = _game.get_node("Interior/Stations/Maps/PilotHologram") as PilotHologram
	var eye: Vector3 = (WorldShot.camera_spec("pilot_eye")["pos"] as Vector3)
	var views: Dictionary = {
		"seat": [eye, eye + LOOK_DOWN],
		"behind": [eye + BEHIND_OFFSET, eye + LOOK_DOWN * 0.5],
	}
	var ok: bool = true
	for view: String in ["seat", "behind"]:
		for on: bool in [true, false]:
			holo.apply_state(on, holo.holo.meters_per_unit)
			var pts: Array = views[view]
			var path: String = "%s/%s_%s.png" % [args[0], view, "on" if on else "off"]
			ok = (await _shoot(pts[0] as Vector3, pts[1] as Vector3, path)) and ok
	await get_tree().create_timer(QUIT_GRACE_S).timeout
	get_tree().quit(0 if ok else 1)


func _shoot(from: Vector3, at: Vector3, path: String) -> bool:
	_cam.look_at_from_position(from, at, Vector3.UP)
	for i: int in range(FRAMES):
		var c: SubController = _game.get_node("SubController") as SubController
		c.model.position = Vector3(0.0, -_depth, 0.0)
		c.model.velocity = Vector3.ZERO
		c.model.tank_water_t = c.model.tank_capacity_t * 0.5
		_cam.current = true
		await RenderingServer.frame_post_draw
	var err: Error = get_viewport().get_texture().get_image().save_png(path)
	print("[shot] wrote %s (%s)" % [path, error_string(err)])
	return err == OK
