extends TestCase
## Off-map pins ride the hologram's edge: [EdgeMarker] geometry and [HoloMap] placement, on the pilot's disc and the table's D.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var game: Game
var chart: MapModel
var table_holo: HoloMap
var pilot_holo: HoloMap


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	game.start_session()
	chart = game.get_node("MapModel") as MapModel
	table_holo = game.get_node("Interior/Stations/Maps/MapTable/TableHolo") as HoloMap
	pilot_holo = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	(game.get_node("World/Apex") as ApexMonster).set_active(false)


func after_each() -> void:
	game.end_session()
	game.free()


func _frames(n: int) -> void:
	for i: int in range(n):
		await runner.get_tree().process_frame


## The pin marker node for [param id] on [param h].
func _marker(h: HoloMap, id: int) -> Node3D:
	for n: Node3D in h.pin_markers():
		if int(n.get_meta(&"pin_id")) == id:
			return n
	return null


func _add(w: Vector3, kind: int) -> int:
	chart.add_pin(w, kind)
	return int((chart.pins.back() as Dictionary)["id"])


## World point whose display-local XZ is [param xz] on [param h] (current frame).
func _world_at(h: HoloMap, xz: Vector2) -> Vector3:
	return h.to_world(Vector3(xz.x, 0.0, xz.y))


func test_helper_inside_and_disc() -> void:
	expect(EdgeMarker.is_inside(0.1, 0.1, false, -0.55, Vector2(0.05, 0.05)), "inside the disc")
	expect(not EdgeMarker.is_inside(0.1, 0.1, false, -0.55, Vector2(0.08, 0.08)), "outside the disc")
	var r: Dictionary = EdgeMarker.place(0.1, 0.1, false, -0.55, Vector2(0.4, 0.3), 0.025)
	expect(not bool(r["inside"]), "outside")
	expect((r["pos"] as Vector2).is_equal_approx(Vector2(0.8, 0.6) * 0.125), "radius 0.1 + 0.025 along the ray (%s)" % r["pos"])
	expect((r["dir"] as Vector2).is_equal_approx(Vector2(0.8, 0.6)), "direction outward")


func test_helper_d_outline_and_flat_back() -> void:
	# Straight back: the flat edge at z = -0.55 * 0.36, not the ellipse's -0.36.
	var r: Dictionary = EdgeMarker.place(0.6, 0.36, true, -0.55, Vector2(0.0, -5.0), 0.025)
	expect(not bool(r["inside"]), "beyond the flat back")
	expect(absf((r["pos"] as Vector2).y - (-0.55 * 0.36 - 0.025)) < 0.0001, "flat back plus offset (%s)" % r["pos"])
	# A point between the flat edge and the ellipse's back is already outside the D.
	expect(not EdgeMarker.is_inside(0.6, 0.36, true, -0.55, Vector2(0.0, -0.3)), "behind the flat edge is outside")
	# Forward and sideways it is the ellipse.
	var f: Dictionary = EdgeMarker.place(0.6, 0.36, true, -0.55, Vector2(5.0, 0.0), 0.025)
	expect(absf((f["pos"] as Vector2).x - 0.625) < 0.0001, "side is the ellipse")
	# Diagonal back: lands on whichever edge the ray meets first, and that point is on the outline.
	var c: Vector2 = EdgeMarker.crossing(0.6, 0.36, true, -0.55, Vector2(-1.0, -1.0))
	expect(c.normalized().is_equal_approx(Vector2(-1, -1).normalized()), "on the ray")
	expect(EdgeMarker.is_inside(0.6, 0.36, true, -0.55, c * 0.999), "crossing is on the outline")
	expect(not EdgeMarker.is_inside(0.6, 0.36, true, -0.55, c * 1.001), "and just past it is outside")


func test_inside_pin_is_a_normal_marker() -> void:
	await _frames(3)
	for h: HoloMap in [table_holo, pilot_holo]:
		var spot: Vector2 = Vector2(0.02, 0.01)
		var w: Vector3 = _world_at(h, spot)
		chart.add_pin(w, MapModel.Kind.WAYPOINT)
		await _frames(2)
		var n: MeshInstance3D = h.pin_markers().back() as MeshInstance3D
		expect(not bool(n.get_meta(&"edge", false)), "normal glyph")
		expect(n.mesh == n.get_meta(&"normal_mesh"), "normal mesh")
		expect(n.position.is_equal_approx(h.to_display(w)), "at to_display(pos)")


func test_outside_pin_sits_on_the_ray_at_outline_plus_offset() -> void:
	await _frames(3)
	var off: float = pilot_holo.edge_tuning.offset_m
	for h: HoloMap in [table_holo, pilot_holo]:
		for xz: Vector2 in [Vector2(2.0, 1.0), Vector2(-1.5, 2.0), Vector2(0.3, -4.0), Vector2(-3.0, -0.5)]:
			var w: Vector3 = _world_at(h, xz)
			var p: Dictionary = h.edge_placement(w)
			expect(not bool(p["inside"]), "outside %s" % xz)
			var pos: Vector3 = p["pos"] as Vector3
			var flat: Vector2 = Vector2(pos.x, pos.z)
			expect(flat.normalized().is_equal_approx(xz.normalized()), "on the centre-to-pin ray %s" % xz)
			var c: Vector2 = EdgeMarker.crossing(h.clip_rx, h.clip_rz, h.d_shaped, h.d_flat_z, xz)
			expect(absf(flat.length() - (c.length() + off)) < 0.0001, "outline distance plus offset %s" % xz)
	# The D's flat back.
	var back: Dictionary = table_holo.edge_placement(_world_at(table_holo, Vector2(0.0, -3.0)))
	expect(absf((back["pos"] as Vector3).z - (table_holo.d_flat_z * table_holo.clip_rz - off)) < 0.0001, "beyond the flat back edge")
	# The marker node shows the chevron.
	var id: int = _add(_world_at(pilot_holo, Vector2(2.0, 1.0)), MapModel.Kind.WAYPOINT)
	await _frames(2)
	var n: MeshInstance3D = _marker(pilot_holo, id) as MeshInstance3D
	expect(bool(n.get_meta(&"edge", false)), "edge glyph")
	expect(n.mesh != n.get_meta(&"normal_mesh"), "chevron mesh")


func test_edge_height_is_relief_height_at_the_crossing() -> void:
	await _frames(3)
	var h: HoloMap = table_holo
	h.set_zoom(h.max_meters_per_unit)
	await _frames(2)
	var site: Node = game.get_node("World/Site")
	var heights: Array[float] = []
	for i: int in range(24):
		var xz: Vector2 = Vector2.from_angle(TAU * float(i) / 24.0) * 5.0
		var p: Dictionary = h.edge_placement(_world_at(h, xz))
		var edge: Vector2 = EdgeMarker.crossing(h.clip_rx, h.clip_rz, h.d_shaped, h.d_flat_z, xz)
		var w: Vector3 = h.to_world(Vector3(edge.x, 0, edge.y))
		var want: float = (float(site.call(&"height_at", w.x, w.z)) - h.relief_floor_y) * (h.height / h.relief_depth_m) + HoloMap.RELIEF_MARGIN * h.edge_tuning.lift
		expect(absf((p["pos"] as Vector3).y - want) < 0.0001, "height from the relief at the edge point (%s vs %s)" % [(p["pos"] as Vector3).y, want])
		heights.append((p["pos"] as Vector3).y)
	var lo: float = heights.min()
	var hi: float = heights.max()
	expect(hi - lo > 0.0001, "different ground gives different heights (%s..%s)" % [lo, hi])


func test_pin_switches_between_edge_and_normal() -> void:
	await _frames(3)
	var h: HoloMap = table_holo
	h.follow_sub = false
	var far: Vector3 = _world_at(h, Vector2(0.9, 0.1))
	var id: int = _add(far, MapModel.Kind.WAYPOINT)
	await _frames(2)
	var n: MeshInstance3D = _marker(h, id) as MeshInstance3D
	expect(bool(n.get_meta(&"edge", false)), "off the table at first")
	# Zoom out: it comes into range.
	h.set_zoom(h.meters_per_unit * 4.0)
	await _frames(2)
	expect(not bool(n.get_meta(&"edge", false)), "in range after zooming out")
	expect(n.mesh == n.get_meta(&"normal_mesh"), "normal mesh again")
	expect(n.position.is_equal_approx(h.to_display(far)), "at to_display(pos)")
	# Pan away: it leaves.
	h.focus += Vector3(h.meters_per_unit * 3.0, 0, 0)
	await _frames(2)
	expect(bool(n.get_meta(&"edge", false)), "off again after panning")
	# Rotate the table: the same pin can come into range.
	h.focus = Vector3(far.x, h.focus.y, far.z)
	await _frames(2)
	expect(not bool(n.get_meta(&"edge", false)), "centred on it")


func test_contacts_marks_and_objective_are_not_moved() -> void:
	await _frames(3)
	var h: HoloMap = pilot_holo
	var target: Node3D = game.get_node("World/ScanTarget") as Node3D
	var obj: MeshInstance3D = null
	for c: Node in h.get_node("Markers").get_children():
		if c is MeshInstance3D and c.mesh is SphereMesh and (c.mesh as SphereMesh).radial_segments == 4:
			obj = c as MeshInstance3D
	expect(obj != null, "found the objective marker")
	if obj != null and target != null:
		var want: Vector3 = h.to_display(target.position) + Vector3(0, h.marker_size * 1.5, 0)
		expect(obj.position.is_equal_approx(want), "objective stays at its real spot, even off the disc")
	var layer: NetworkContactsLayer = h.contacts_layer()
	expect(layer != null, "contacts layer exists")
	expect(h.get_node("Markers/Marks").get_child_count() == 0 or not h.show_marks, "marks untouched")


func test_chevron_glyph_is_built_from_the_tuning() -> void:
	var t: EdgeMarkerTuning = load("res://src/map/edge_marker_tuning.tres") as EdgeMarkerTuning
	var m: Mesh = EdgeMarker.chevron_mesh(t.glyph_length_m, t.glyph_width_m)
	expect_eq(m.get_surface_count(), 1, "one surface")
	var aabb: AABB = m.get_aabb()
	expect(absf(aabb.size.z - t.glyph_length_m) < 0.0001 and absf(aabb.size.x - t.glyph_width_m) < 0.0001, "glyph size from the tuning")
