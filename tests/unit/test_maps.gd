extends TestCase
## Shared chart, holograms, map table picking and sonar contact marks,
## in a real Game scene, offline.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var game: Game
var chart: MapModel
var table: MapTable
var pilot_holo: HoloMap
var controller: SubController


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	game.start_session()
	chart = game.get_node("MapModel") as MapModel
	table = game.get_node("Interior/Stations/Maps/MapTable") as MapTable
	pilot_holo = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	controller = game.get_node("SubController") as SubController
	var apex: ApexMonster = game.get_node("World/Apex") as ApexMonster
	apex.set_active(false)


func after_each() -> void:
	game.end_session()
	game.free()


func _frames(n: int) -> void:
	for i: int in range(n):
		await runner.get_tree().physics_frame


func test_pins_add_and_remove() -> void:
	chart.add_pin(Vector3(10, -50, -100), MapModel.Kind.DANGER)
	chart.add_pin(Vector3(20, -60, -120), MapModel.Kind.WAYPOINT)
	expect_eq(chart.pins.size(), 2)
	var id: int = int(chart.pins[0]["id"])
	chart.remove_pin(id)
	expect_eq(chart.pins.size(), 1)
	expect(chart.pin_by_id(id).is_empty())


func test_pins_show_on_both_holograms() -> void:
	chart.add_pin(Vector3(0, -40, -60), MapModel.Kind.APEX)
	await runner.get_tree().process_frame
	await runner.get_tree().process_frame
	expect_eq(pilot_holo.pin_markers().size(), 1, "pilot map shows the pin")
	expect_eq(table.holo.pin_markers().size(), 1, "map table shows the pin")


func test_display_mapping_round_trips() -> void:
	await runner.get_tree().process_frame
	var p: Vector3 = Vector3(12, -80, -150)
	expect(table.holo.to_world(table.holo.to_display(p)).distance_to(p) < 0.01)


func test_heading_up_puts_the_bow_away_from_the_pilot() -> void:
	controller.enabled = false
	controller.model.position = Vector3(0, -40, -100)
	# Turn the sub to face east (+X); the pilot map should still show what's
	# ahead of the bow at -Z on the display.
	game.sub_frame.set_pose(Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(0, -40, -100)))
	await runner.get_tree().process_frame
	var ahead: Vector3 = pilot_holo.to_display(Vector3(50, -40, -100)) - pilot_holo.to_display(Vector3(0, -40, -100))
	expect(ahead.z < -0.1 and absf(ahead.x) < 0.01, "ahead of the bow is up the display (%s)" % ahead)


func test_table_click_picks_the_real_terrain() -> void:
	controller.enabled = false
	table.holo.follow_sub = false
	var site: TerrainSite = game.get_node("World/Site") as TerrainSite
	var at: Vector3 = site.start_point()
	var ground: float = site.height_at(at.x, at.z)
	table.holo.focus = Vector3(at.x, ground, at.z)
	# Terrain only has collision near the sub, so put it over the start point (the relief depth range no longer
	# makes the fallback mid-depth plane coincide with this ground, #1729).
	game.sub_frame.set_pose(Transform3D(Basis(), Vector3(at.x, ground + 30.0, at.z)))
	await _frames(5)
	# A ray straight down through the display over the start point's ground.
	# Off the exact centre line: a ray along a mesh seam can slip between two triangles.
	var over: Vector3 = table.holo.to_display(Vector3(at.x + 1.3, 0, at.z + 0.7))
	var from_r: Vector3 = table.holo.global_transform * Vector3(over.x, table.holo.height + 0.2, over.z)
	var hit: Variant = table.pick_world_from_ray(from_r, -table.holo.global_basis.y)
	expect(hit != null, "the ray should find terrain")
	if hit != null:
		var p: Vector3 = hit as Vector3
		expect(absf(p.y - site.height_at(p.x, p.z)) < 15.0, "landed on the ground (%s)" % p)


## A ray straight down through display XZ [param xz], from above the volume, in render space.
func _down_ray(xz: Vector2) -> Array:
	var h: HoloMap = table.holo
	var from_r: Vector3 = h.to_global(Vector3(xz.x, h.height + 0.3, xz.y))
	return [from_r, -h.global_basis.y.normalized()]


func _view_site_far_from_sub() -> TerrainSite:
	controller.enabled = false
	table.holo.follow_sub = false
	var site: TerrainSite = game.get_node("World/Site") as TerrainSite
	var at: Vector3 = site.start_point()
	table.holo.focus = Vector3(at.x, site.height_at(at.x, at.z), at.z)
	# The sub is nowhere near the viewed ground: no physics collision exists there.
	game.sub_frame.set_pose(Transform3D(Basis(), Vector3(at.x + 3000.0, -40.0, at.z)))
	return site


func test_pick_lands_on_the_displayed_relief_without_collision() -> void:
	var site: TerrainSite = _view_site_far_from_sub()
	await _frames(5)
	var h: HoloMap = table.holo
	var checked: int = 0
	for xz: Vector2 in [Vector2(0.13, 0.07), Vector2(-0.2, 0.1), Vector2(0.25, -0.15)]:
		var ray: Array = _down_ray(xz)
		var hit: Variant = table.pick_world_from_ray(ray[0] as Vector3, ray[1] as Vector3)
		expect(hit != null, "ray at %s finds the relief" % xz)
		if hit == null:
			continue
		var p: Vector3 = hit as Vector3
		expect(absf(p.y - site.height_at(p.x, p.z)) < 1.0, "on the surface (%s vs %s)" % [p.y, site.height_at(p.x, p.z)])
		var d: Vector3 = h.to_display(p)
		expect(absf(d.x - xz.x) < 0.01 and absf(d.z - xz.y) < 0.01, "under the cursor")
		checked += 1
	expect(checked > 0)


func test_pick_takes_the_first_crossing_of_a_slanted_ray() -> void:
	var site: TerrainSite = _view_site_far_from_sub()
	await _frames(5)
	var h: HoloMap = table.holo
	# From the front edge, looking across and down: the first surface point met, not a later one.
	var from_r: Vector3 = h.to_global(Vector3(0.0, h.height + 0.2, 0.45))
	var target: Vector3 = h.to_global(Vector3(0.0, 0.0, -0.3))
	var dir: Vector3 = (target - from_r).normalized()
	var hit: Variant = table.pick_display_from_ray(from_r, dir)
	if hit == null:
		return
	var d: Vector3 = hit as Vector3
	var local_from: Vector3 = h.to_local(from_r)
	var local_dir: Vector3 = (h.to_local(from_r + dir) - local_from).normalized()
	# No point earlier along the ray is below the relief.
	var t_hit: float = (d - local_from).length()
	var t: float = 0.0
	while t < t_hit - 0.02:
		var q: Vector3 = local_from + local_dir * t
		var s: float = h.relief_surface_height(Vector2(q.x, q.z))
		expect(is_nan(s) or q.y > s - 0.002, "ray is above the relief before the hit")
		t += 0.01
	expect(absf(d.y - h.relief_surface_height(Vector2(d.x, d.z))) < 0.002)


func test_pick_misses_outside_the_outline_and_over_the_relief() -> void:
	_view_site_far_from_sub()
	await _frames(5)
	var h: HoloMap = table.holo
	var ray: Array = _down_ray(Vector2(h.clip_rx + 0.2, 0.0))
	expect(table.pick_world_from_ray(ray[0] as Vector3, ray[1] as Vector3) == null, "outside the outline")
	# Passing over the whole display, level and above the top.
	var from_r: Vector3 = h.to_global(Vector3(-1.0, h.height + 0.3, 0.0))
	var across: Vector3 = h.global_basis.x.normalized()
	expect(table.pick_world_from_ray(from_r, across) == null, "passing over the relief")
	var before: int = chart.pins.size()
	var cam: Camera3D = Camera3D.new()
	runner.add_child(cam)
	cam.current = true
	cam.global_transform = Transform3D(Basis.looking_at(Vector3.UP), h.to_global(Vector3(0, 1, 0)))
	table.place_pin_at(runner.get_viewport().get_visible_rect().get_center(), MapModel.Kind.NOTE)
	expect_eq(chart.pins.size(), before, "a missed click places nothing")
	cam.queue_free()


func test_select_and_remove_pick_nearest_the_hit_point() -> void:
	_view_site_far_from_sub()
	await _frames(5)
	var h: HoloMap = table.holo
	var ray: Array = _down_ray(Vector2(0.1, 0.1))
	var hit: Variant = table.pick_world_from_ray(ray[0] as Vector3, ray[1] as Vector3)
	expect(hit != null)
	if hit == null:
		return
	var w: Vector3 = hit as Vector3
	chart.add_pin(w + h.to_world(Vector3(0.03, 0, 0)) - h.to_world(Vector3.ZERO), MapModel.Kind.NOTE)
	chart.add_pin(w + h.to_world(Vector3(0.2, 0, 0)) - h.to_world(Vector3.ZERO), MapModel.Kind.NOTE)
	await _frames(3)
	var d: Vector3 = h.to_display(w)
	var near_id: int = table.pin_near_point(Vector3(d.x + 0.02, d.y, d.z))
	expect(near_id != -1, "a pin within reach of the hit")
	if near_id != -1:
		expect_eq(int(chart.pins[0]["id"]), near_id, "the closer pin")
	expect_eq(table.pin_near_point(Vector3(d.x - 0.4, d.y, d.z)), -1, "nothing near a far point")
	expect_eq(table.site_near_point(Vector3(9.0, 9.0, 9.0)), null, "no site far away")


func test_sonar_contact_mark_at_bearing_and_range() -> void:
	controller.enabled = false
	game.sub_frame.set_pose(Transform3D(Basis(), Vector3(0, -40, -100)))
	var seat: SonarSeat = game.get_node("Interior/Stations/Sonar/Seat") as SonarSeat
	var wheel: HydrophoneWheel = game.get_node("Interior/Stations/Sonar/Controls/Trackball") as HydrophoneWheel
	wheel.host_set_value(90.0)  # Starboard beam.
	seat.contact_range_m = 200.0
	seat.mark_contact()
	expect_eq(chart.pins.size(), 1)
	var p: Vector3 = chart.pins[0]["pos"] as Vector3
	expect(p.distance_to(Vector3(200, -40, -100)) < 1.0, "contact 200 m to starboard (%s)" % p)
	expect_eq(int(chart.pins[0]["kind"]), MapModel.Kind.CONTACT as int)


func test_dive_reset_clears_the_chart() -> void:
	chart.add_pin(Vector3.ZERO, MapModel.Kind.NOTE)
	(game.get_node("DiveDirector") as DiveDirector).reset_dive()
	expect_eq(chart.pins.size(), 0)


func test_mark_intensity_decays_and_clamps() -> void:
	expect_eq(MapModel.mark_intensity(0.0, 60.0), 1.0)
	expect(absf(MapModel.mark_intensity(30.0, 60.0) - 0.5) < 0.001)
	expect_eq(MapModel.mark_intensity(60.0, 60.0), 0.0)
	expect_eq(MapModel.mark_intensity(500.0, 60.0), 0.0)
	expect_eq(MapModel.mark_intensity(-5.0, 60.0), 1.0)


func test_mark_trail_is_newest_brightest() -> void:
	var t0: int = Time.get_ticks_msec()
	for i: int in range(3):
		chart.marks.append({"id": i + 1, "pos": Vector3.ZERO, "author": 1, "born": t0 - (3 - i) * 10000})
	var trail: Array[Dictionary] = chart.mark_trail(t0)
	expect_eq(trail.size(), 3)
	expect_eq(int(trail[0]["id"]), 3)
	expect(float(trail[0]["intensity"]) > float(trail[1]["intensity"]))
	expect(float(trail[1]["intensity"]) > float(trail[2]["intensity"]))


func test_expired_marks_are_pruned_and_host_add_replicates_via_set() -> void:
	chart.add_mark(Vector3(1, -40, -50))
	expect_eq(chart.marks.size(), 1, "host-side add yields an entry")
	var wire: Array = chart._marks_to_wire()
	expect_eq(wire.size(), 1)
	chart._rpc_set_marks(wire)
	expect_eq(chart.marks.size(), 1, "the replicated list round-trips")
	var now: int = Time.get_ticks_msec()
	chart.marks[0]["born"] = now - int(chart.mark_fade_s * 1000.0) - 1000
	expect(chart.prune_marks(now))
	expect(chart.marks.is_empty())


func test_bearing_display_is_heading_up_and_uses_shared_cone_constant() -> void:
	await _frames(2)
	var bezel: FlatChart = game.get_node_or_null("Interior/Stations/Sonar/ScreenMount/Chart") as FlatChart
	expect(bezel != null, "bezel display exists")
	controller.enabled = false
	for deg: float in [0.0, 37.0, 150.0, 271.0]:
		var pos: Vector3 = Vector3(0, -40, -100)
		game.sub_frame.set_pose(Transform3D(Basis(Vector3.UP, deg_to_rad(deg)), pos))
		await _frames(2)
		var c: Vector2 = bezel.to_display(pos)
		expect(c.distance_to(Vector2(bezel.resolution, bezel.resolution) * 0.5) < 0.01, "sub at the centre (%s)" % c)
		var fwd: Vector3 = game.sub_frame.sub_transform.basis * Vector3.FORWARD
		var ahead: Vector2 = bezel.to_display(pos + fwd * 50.0) - c
		expect(ahead.y < -0.01 and absf(ahead.x) < 0.01, "bow is up the display at %s deg (%s)" % [deg, ahead])
