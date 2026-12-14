class_name Game
extends Node3D
## Root of a running dive. Always present in the main scene so node paths for
## spawning and replication exist on every peer before a session starts.
## The host spawns one Player per peer, named after the peer id.

## Loaded on first spawn, not preloaded: Player -> PilotSeat/HoloMap -> Game would otherwise be a load cycle
## that leaves the scene empty when player.tscn is the first of them to load.
const PLAYER_SCENE_PATH: String = "res://src/player/player.tscn"
## Spawn points in the midships aisle, sub-local: between the map table (port) and the sonar desk and seat
## (starboard), forward of the lock-out trunk. tests/unit/test_spawn_points.gd checks them against SubLayout.
const SPAWN_POINTS: Array[Vector3] = [
	Vector3(-0.2, 0.1, -2.9), Vector3(0.2, 0.1, -2.2), Vector3(-0.2, 0.1, -1.5), Vector3(0.2, 0.1, -0.8),
]

@onready var sub_frame: SubFrame = $SubFrame
@onready var players: Node3D = $Players

## Shallowest and deepest swim band of the apex (world y).
const APEX_Y_BAND: Vector2 = Vector2(-640.0, -30.0)
## The terrain seed. The host's (`--seed <n>`) is sent to each client on join and replaces the client's own.
var site_seed: int = DiveTerrain.DEFAULT_SEED
var site: TerrainSite = null

## Whether the terrain is generated on a worker behind a [LoadingScreen] (a rendered run) or on the calling thread
## (headless runs: tests, the autotest). Set it before the Game enters the tree.
var async_start: bool = DisplayServer.get_name() != "headless"
## Emitted when this peer's start area is ready and the crew may be placed (at once for a synchronous start).
signal start_ready

var _active: bool = false
var _start_ready_marked: bool = false
var _job: TerrainJob = null
var _loading: LoadingScreen = null
## True once the ground around the start is in, so this peer may be placed. Never waits for another peer.
var _placeable: bool = true


## The site is built as the Game enters the tree, before any child's _ready, so the sub, the apex and the scan
## target read the ground they will be placed on.
func _enter_tree() -> void:
	StartupTimings.begin()
	site_seed = LaunchArgs.parse(OS.get_cmdline_user_args()).site_seed
	if async_start:
		_placeable = false
		site = get_node_or_null("World/Site") as TerrainSite
	else:
		_build_site()
	StartupTimings.mark("game_enter_tree_total")


func _ready() -> void:
	AudioBuses.ensure()
	InputSetup.ensure_actions()
	sub_frame.add_to_group(&"sub_frame")
	Net.peer_joined.connect(_on_peer_joined)
	Net.peer_left.connect(_on_peer_left)
	StartupTimings.mark("game_ready_children_and_setup")
	if async_start:
		_begin_load()
	else:
		_build_network(DiveTerrain.output(site_seed))
		StartupTimings.mark("game_build_network")


func _build_site() -> void:
	site = get_node_or_null("World/Site") as TerrainSite
	var out: TerrainOutput = DiveTerrain.output(site_seed)
	if site == null or out == null:
		push_error("No dive terrain for seed %d" % site_seed)
		return
	StartupTimings.mark("site_dive_terrain_output")
	# A headless run (tests, the autotest) carves no rock formations either: like the detail fill, they keep the worker
	# pool busy, and the autotest's three instances share one runner.
	site.show_formations = DisplayServer.get_name() != "headless"
	site.build(out)
	StartupTimings.mark("site_build_macro")
	# Fine detail fills in on the worker pool; a headless run (tests, the autotest) stays on the macro ground.
	if DisplayServer.get_name() != "headless":
		# The detail is of the map that is played, which a rejected seed replaces (DiveTerrain, seed policy).
		site.begin_detail(DiveTerrain.stations(), DiveTerrain.preset(), DiveTerrain.dive_rules(out.seed_value), out.seed_value)
		if not site.detail_complete.is_connected(_on_detail_complete):
			site.detail_complete.connect(_on_detail_complete)
		StartupTimings.mark("site_begin_detail")
	var sub: SubController = get_node("SubController") as SubController
	sub.start_position = DiveTerrain.sub_start(out)
	if async_start:
		sub.model.position = sub.start_position
	var apex: ApexMonster = get_node("World/Apex") as ApexMonster
	var b: Rect2 = site.territory_bounds()
	apex.site = site
	apex.territory = AABB(Vector3(b.position.x, APEX_Y_BAND.x, b.position.y), Vector3(b.size.x, APEX_Y_BAND.y - APEX_Y_BAND.x, b.size.y))
	var seed_pt: Vector3 = site.apex_seed_point()
	apex.spawn_position = seed_pt + Vector3(0.0, ApexMonster.GROUND_CLEARANCE_M * 2.0, 0.0)


## Sets up the [NetworkSystem] from the dive's record (every peer builds the same one) and attaches each placed
## site to the junction serving it. A rebuild for a new seed replaces the previous record.
func _build_network(out: TerrainOutput) -> void:
	if out == null or out.network == null:
		return
	var net: NetworkSystem = get_node_or_null("NetworkSystem") as NetworkSystem
	if net == null:
		net = NetworkSystem.new()
		net.name = "NetworkSystem"
		add_child(net)
	net.splice_seed = site_seed
	net.setup(out.network)
	StartupTimings.mark("network_system_setup")
	for site_id: Variant in out.network.site_junctions:
		net.attach_site(site_id, out.network.site_junctions[site_id] as int)
	var net_site: NetworkSite = get_node_or_null("World/NetworkSite") as NetworkSite
	if net_site != null and site != null:
		var trunk: LockoutTrunk = null
		var found: Array[Node] = find_children("*", "LockoutTrunk", true, false)
		if not found.is_empty():
			trunk = found[0] as LockoutTrunk
		net_site.build(out.network, site, net, trunk)


## Host to client on join: the host's terrain seed wins over the client's own `--seed`.
@rpc("authority", "call_remote", "reliable")
func _rpc_set_site_seed(host_seed: int) -> void:
	apply_site_seed(host_seed)


## Rebuilds the terrain (and what is placed on it) if [param new_seed] differs from the current one.
func apply_site_seed(new_seed: int) -> void:
	if new_seed == site_seed:
		return
	site_seed = new_seed
	if async_start:
		_begin_load()
		return
	_build_site()
	_build_network(DiveTerrain.output(site_seed))
	var sub: SubController = get_node("SubController") as SubController
	sub.model.position = sub.start_position
	var target: ScanTarget = get_node_or_null("World/ScanTarget") as ScanTarget
	if target != null:
		target.place_on_site()


## Starts the terrain for [member site_seed] on a worker and shows the loading screen. The site, network and sub
## start are built when it finishes ([method _finish_load]); [signal start_ready] follows the detail tiles.
func _begin_load() -> void:
	_placeable = false
	_job = DiveTerrain.begin_output(site_seed)
	if _loading == null or not is_instance_valid(_loading):
		_loading = LoadingScreen.new()
		add_child(_loading)
	_loading.update(_job.stage, LoadingScreen.generation_fraction(_job.progress()))
	StartupTimings.mark("load_begin")
	set_process(true)


func _poll_load() -> void:
	if _job != null:
		if _job.poll():
			_job = null
			StartupTimings.mark("load_job_poll")
			_finish_load()
		else:
			_loading.update(_job.stage, LoadingScreen.generation_fraction(_job.progress()))
		return
	if site != null and not _placeable:
		var p: Vector2i = site.start_progress()
		_loading.update(&"detail", LoadingScreen.detail_fraction(p.x, p.y))


## The terrain is in: place the site, the network and the sub, then begin the detail fill. Each is a cached read.
func _finish_load() -> void:
	_loading.update(&"placing", LoadingScreen.GENERATION_SHARE)
	var out: TerrainOutput = DiveTerrain.output(site_seed)
	_build_site()
	StartupTimings.mark("load_build_site")
	_build_network(out)
	StartupTimings.mark("load_build_network")
	if out != null:
		var apex: ApexMonster = get_node("World/Apex") as ApexMonster
		if multiplayer.is_server():
			apex.reset_to_spawn()
		var target: ScanTarget = get_node_or_null("World/ScanTarget") as ScanTarget
		if target != null:
			target.place_on_site()
	if site == null or site.output == null or DisplayServer.get_name() == "headless":
		_on_start_ready()
	else:
		site.start_ready.connect(_on_start_ready, CONNECT_ONE_SHOT)
		_loading.attach(site)
		_loading.update(&"detail", LoadingScreen.detail_fraction(0, 1))


## This peer's start area is in. Removes the screen and places the crew (the host spawns the players it was holding).
func _on_start_ready() -> void:
	_placeable = true
	if _loading != null and is_instance_valid(_loading):
		_loading.finish()
	_loading = null
	StartupTimings.mark("load_start_ready", true)
	start_ready.emit()
	if _active and multiplayer.is_server():
		_spawn_crew()


## The hull pose is static state: a game that leaves the tree (a rebuilt dive, a test) must not leave creatures
## steering round a sub that is gone.
func _exit_tree() -> void:
	GroundCreatureGuard.clear()


func _process(_delta: float) -> void:
	if async_start and (_job != null or not _placeable):
		_poll_load()
	if StartupTimings.is_active() and _active:
		_poll_startup()
	if site == null or site.output == null:
		return
	GroundCreatureGuard.set_hull(sub_frame.sub_transform)
	var view: Vector3 = sub_frame.sub_transform.origin
	var focus: Array[Vector3] = [view]
	var apex: ApexMonster = get_node_or_null("World/Apex") as ApexMonster
	if apex != null and apex.active:
		focus.append(apex.position)
	site.update_focus(view, focus)
	var net_site: NetworkSite = get_node_or_null("World/NetworkSite") as NetworkSite
	if net_site != null:
		net_site.update_focus(view)


## Logs when the background detail fill has finished every tile (after the crew can already move).
func _on_detail_complete() -> void:
	print("[startup] detail fill complete at %d ms since launch" % Time.get_ticks_msec())


## Start-up timing: marks when the start area is ready (at once when headless, which has no detail fill), then
## ends the table on the first frame after that, when the crew can move.
func _poll_startup() -> void:
	if not _start_ready_marked:
		if _placeable and (DisplayServer.get_name() == "headless" or (site != null and site.is_start_ready())):
			_start_ready_marked = true
			StartupTimings.mark("wait_is_start_ready")
		return
	StartupTimings.finish("first_playable_frame")


func start_session() -> void:
	if _active:
		return
	_active = true
	StartupTimings.mark("start_session_pre")
	if multiplayer.is_server():
		(get_node("SessionLog") as SessionLog).open_log()
		# Alone in a development build: the helm runs the ballast too.
		if DevOverlay.allowed() and multiplayer.get_peers().is_empty() and not OS.get_cmdline_user_args().has("--crew"):
			DevSettings.single_player = true
			print("[dev] single-player mode on (alone; F5 toggles)")
		if OS.get_cmdline_user_args().has("--no-apex"):
			(get_node("World/Apex") as ApexMonster).set_active(false)
		if _placeable:
			_spawn_crew()
	StartupTimings.mark("start_session_spawn")


## Host: places the local player and every connected peer (once this peer's ground is in).
func _spawn_crew() -> void:
	_spawn_player(Net.local_id())
	for peer_id: int in multiplayer.get_peers():
		_spawn_player(peer_id)


func end_session() -> void:
	_active = false
	(get_node("SessionLog") as SessionLog).close_log()
	for child: Node in players.get_children():
		child.queue_free()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Host: sends every crew member back to a spawn point.
func respawn_players() -> void:
	var i: int = 0
	for child: Node in players.get_children():
		var p: Player = child as Player
		if p == null:
			continue
		var spot: Vector3 = SPAWN_POINTS[i % SPAWN_POINTS.size()]
		i += 1
		if p.get_multiplayer_authority() == Net.local_id():
			p.teleport(spot)
		else:
			p.rpc_teleport.rpc_id(p.get_multiplayer_authority(), spot)


func local_player() -> Player:
	return players.get_node_or_null(str(Net.local_id())) as Player


func _on_peer_joined(peer_id: int) -> void:
	if multiplayer.is_server() and peer_id != Net.local_id():
		_rpc_set_site_seed.rpc_id(peer_id, site_seed)
	if _active and _placeable and multiplayer.is_server():
		_spawn_player(peer_id)


func _on_peer_left(peer_id: int) -> void:
	if multiplayer.is_server():
		var p: Node = players.get_node_or_null(str(peer_id))
		if p != null:
			p.queue_free()


func _spawn_player(peer_id: int) -> void:
	if players.has_node(str(peer_id)):
		return
	var p: Player = (load(PLAYER_SCENE_PATH) as PackedScene).instantiate() as Player
	p.name = str(peer_id)
	p.position = SPAWN_POINTS[players.get_child_count() % SPAWN_POINTS.size()]
	players.add_child(p, true)
