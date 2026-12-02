extends Node
## Review shots of off-map waypoints riding the hologram's edge (needs a display server):
##   xvfb-run -a godot --path . --resolution 960x540 res://tests/holo_edge_marker_shot.tscn -- <out_table.png> <out_pilot.png> [depth_m]
## One oblique shot of the map table's hologram and one of the pilot's, each with waypoints off the map, the sub held at depth_m (default 120).

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")
const FRAMES: int = 25
const QUIT_GRACE_S: float = 5.0

var _game: Game
var _cam: Camera3D
var _depth: float = 120.0


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() < 2:
		printerr("usage: -- <out_table.png> <out_pilot.png> [depth_m]")
		get_tree().quit(2)
		return
	if args.size() > 2 and args[2].is_valid_float():
		_depth = float(args[2])
	DevSettings.no_creatures = true
	_game = GAME_SCENE.instantiate() as Game
	add_child(_game)
	_game.start_session()
	(_game.get_node("World/Apex") as ApexMonster).set_active(false)
	_cam = Camera3D.new()
	_game.add_child(_cam)
	_cam.near = 0.01
	_cam.fov = 55.0
	var table: HoloMap = _game.get_node("Interior/Stations/Maps/MapTable/TableHolo") as HoloMap
	var pilot: HoloMap = _game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	var chart: MapModel = _game.get_node("MapModel") as MapModel
	for off: Vector3 in [Vector3(900, -100, -300), Vector3(-700, -80, 400), Vector3(150, -120, -1500)]:
		chart.add_pin(off, MapModel.Kind.WAYPOINT)
	var ok: bool = await _shoot(table, Vector3(0.2, 0.75, 1.5), Vector3(0, 0.1, 0), args[0])
	ok = (await _shoot(pilot, Vector3(0.0, 0.14, 0.24), Vector3(0, 0.02, 0), args[1])) and ok
	await get_tree().create_timer(QUIT_GRACE_S).timeout
	get_tree().quit(0 if ok else 1)


func _shoot(holo: HoloMap, from: Vector3, at: Vector3, path: String) -> bool:
	_cam.look_at_from_position(holo.to_global(from), holo.to_global(at), Vector3.UP)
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
