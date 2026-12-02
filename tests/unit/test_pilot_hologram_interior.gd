extends TestCase
## The interior's pilot hologram (#1945): a disc between the pilot wings, parallel to the deck,
## on the map table's shader and relief with its cut-edge walls, the sub's marker at the centre.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")
## The apex gap between the wings, m (assets/models/stations/pilot_station/component.yaml, gap_mm).
const GAP_M: float = 0.705

var game: Game
var holo: HoloMap
var table: HoloMap
var ctl: PilotHologram


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	game.start_session()
	holo = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	table = game.get_node("Interior/Stations/Maps/MapTable/TableHolo") as HoloMap
	ctl = game.get_node("Interior/Stations/Maps/PilotHologram") as PilotHologram
	(game.get_node("World/Apex") as ApexMonster).set_active(false)


func after_each() -> void:
	game.end_session()
	game.free()


func _frames(n: int) -> void:
	for i: int in range(n):
		await runner.get_tree().process_frame


func _pilot() -> Node3D:
	return game.get_node("Interior/Stations/Pilot") as Node3D


func test_hologram_sits_between_the_wings_parallel_to_the_deck() -> void:
	var anchor: Node3D = _pilot().get_node("Anchors/HologramAnchor") as Node3D
	expect(holo.global_position.is_equal_approx(anchor.global_position), "pinned to the anchor")
	expect(holo.global_basis.y.is_equal_approx(Vector3.UP), "parallel to the deck (Y up)")
	var left: Node3D = _pilot().get_node("Anchors/EmitterLeft") as Node3D
	var right: Node3D = _pilot().get_node("Anchors/EmitterRight") as Node3D
	var lx: float = _pilot().to_local(left.global_position).x
	var rx: float = _pilot().to_local(right.global_position).x
	var hx: float = _pilot().to_local(holo.global_position).x
	expect(hx > minf(lx, rx) + holo.clip_rx and hx < maxf(lx, rx) - holo.clip_rx, "disc lies between the emitters")
	expect(holo.clip_rx + 0.02 <= GAP_M / 2.0, "disc edge clear of the wings (%s)" % holo.clip_rx)
	expect_near(2.0 * holo.clip_rx, 0.75 * GAP_M, 0.01, "about three quarters of the gap")
	expect_near(holo.clip_rx, holo.clip_rz, 0.0001, "round")
	expect(not holo.d_shaped, "a disc")


func test_marker_at_the_centre_and_follows_the_sub() -> void:
	await _frames(3)
	expect(holo.follow_sub, "follows the sub")
	var d: Vector3 = holo.to_display(game.sub_frame.sub_transform.origin)
	expect(Vector2(d.x, d.z).length() < 0.001, "sub marker at the centre")


func test_uses_the_table_shader_relief_and_cut_walls() -> void:
	await _frames(4)
	expect(holo.relief and table.relief, "relief")
	expect(holo.stipple, "stipple")
	expect(holo._shader == table._shader, "same shader")
	expect_near(holo.relief_depth_m, table.relief_depth_m, 0.0001, "same relief depth")
	var wall: HoloCutWall = holo.cut_wall()
	expect(wall != null and wall.mesh != null, "cut-edge wall built")
	if wall != null:
		var m: ShaderMaterial = wall.material_override as ShaderMaterial
		expect(m != null and m.shader == (holo._shader as Shader), "wall uses the hologram shader")
	expect_near(holo.min_meters_per_unit, table.min_meters_per_unit, 0.0001, "same zoom floor")
	expect_near(holo.max_meters_per_unit, table.max_meters_per_unit, 0.0001, "same zoom ceiling")


func test_controller_is_wired() -> void:
	expect(ctl != null and ctl.holo == holo, "controller drives the hologram")
	expect(ctl.seat == _pilot().get_node("Seat"), "bound to the pilot seat")
	expect(ctl.zoom_limits == table, "zoom limited by the table")
	expect_eq(ctl.emitters.size(), 2, "two emitters")
	expect(ctl.emitters.has(_pilot().get_node("Anchors/EmitterLeft")) and ctl.emitters.has(_pilot().get_node("Anchors/EmitterRight")), "on the wing emitters")
	expect_eq(ctl.ray_meshes().size(), 2, "two rays")


func test_old_projector_is_gone() -> void:
	expect(game.get_node_or_null("Interior/Stations/Maps/PilotHolo/PilotProjector") == null, "no projector")
