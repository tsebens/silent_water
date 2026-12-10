extends TestCase
## The relief's cut-edge side faces (src/map/holo_cut_wall.gd, built by HoloMap).

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var game: Game
var table_holo: HoloMap
var pilot_holo: HoloMap


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	game.start_session()
	table_holo = game.get_node("Interior/Stations/Maps/MapTable/TableHolo") as HoloMap
	pilot_holo = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	(game.get_node("World/Apex") as ApexMonster).set_active(false)


func after_each() -> void:
	game.end_session()
	game.free()


func _frames(n: int) -> void:
	for i: int in range(n):
		await runner.get_tree().process_frame


## The wall is clipped to the territory's bounds, and the sub may start outside them (no overlap, no wall): point
## both maps at the territory.
func _look_at_territory() -> void:
	var seed_pt: Vector3 = (game.get_node("World/Site") as TerrainSite).apex_seed_point()
	for h: HoloMap in [table_holo, pilot_holo]:
		h.follow_sub = false
		h.focus = Vector3(seed_pt.x, h.focus.y, seed_pt.z)


func _stub_height(p: Vector2) -> float:
	return 0.5 + p.x * 0.2 + p.y * 0.05


func _check_wall(pts: PackedVector2Array, label: String) -> void:
	var mesh: ArrayMesh = HoloCutWall.build_mesh(pts, _stub_height)
	var arr: Array = mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	expect_eq(v.size(), pts.size() * 2, label + ": a top and a bottom vertex per outline point")
	for i: int in range(pts.size()):
		var top: Vector3 = v[i * 2]
		var bottom: Vector3 = v[i * 2 + 1]
		expect_near(top.y, _stub_height(pts[i]), 0.0001, label + ": top follows the height function")
		expect_near(bottom.y, 0.0, 0.0001, label + ": bottom on the base plane")
		expect(Vector2(top.x, top.z).is_equal_approx(pts[i]) and Vector2(bottom.x, bottom.z).is_equal_approx(pts[i]), label + ": vertex on the outline")
	# Closed loop: the last quad reaches back to vertices 0 and 1.
	var last: int = idx.size() - 6
	expect(idx[last + 2] == 0 and idx[last + 5] == 1, label + ": loop closes")
	expect_eq(idx.size(), pts.size() * 6, label + ": two triangles per segment")


func test_wall_for_ellipse_and_d() -> void:
	_check_wall(HoloMap.outline(0.5, 0.4, false, -0.55, 32), "ellipse")
	_check_wall(HoloMap.outline(0.6, 0.36, true, -0.55, 32), "D")


func test_sync_rebuilds_only_on_change() -> void:
	var wall: HoloCutWall = HoloCutWall.new()
	var pts: PackedVector2Array = HoloMap.outline(0.5, 0.4, false, -0.55, 16)
	expect(wall.sync(Transform3D(), pts, _stub_height), "first sync builds")
	expect(not wall.sync(Transform3D(), pts, _stub_height), "unchanged view does not rebuild")
	expect(wall.sync(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 2.0), Vector3.ZERO), pts, _stub_height), "zoom rebuilds")
	expect(wall.sync(Transform3D(Basis(Vector3.UP, 0.3), Vector3.ZERO), pts, _stub_height), "rotation rebuilds")
	expect(wall.sync(Transform3D(Basis(Vector3.UP, 0.3), Vector3(1, 0, 0)), pts, _stub_height), "pan rebuilds")
	expect_eq(wall.rebuild_count, 4, "four builds")
	wall.free()


func test_holo_maps_have_walls_that_follow_the_view() -> void:
	_look_at_territory()
	await _frames(4)
	for h: HoloMap in [table_holo, pilot_holo]:
		var wall: HoloCutWall = h.cut_wall()
		expect(wall != null and wall.mesh != null and wall.mesh.get_surface_count() == 1, "wall built")
		if wall == null:
			continue
		var m: ShaderMaterial = wall.material_override as ShaderMaterial
		var vs: float = h.height / h.relief_depth_m
		expect(m != null and m.shader == (h._shader as Shader), "uses the hologram shader")
		expect_near(float(m.get_shader_parameter(&"contour_major")), 0.0, 0.00001, "wall: no major contours")
		expect_near(float(m.get_shader_parameter(&"contour_minor")), 0.0, 0.00001, "wall: no minor contours")
		expect(not bool(m.get_shader_parameter(&"stipple_on")), "wall: no stipple")
		expect(float(m.get_shader_parameter(&"alpha")) > 0.0, "wall: has its own alpha")
		expect(float(m.get_shader_parameter(&"rim_strength")) > 0.0, "wall: edge highlight on")
		expect_near(float(m.get_shader_parameter(&"alpha")), HoloMap.WALL_ALPHA, 0.00001, "wall alpha")
		expect(m.get_shader_parameter(&"holo_color") == HoloMap.readout_color(), "wall colour is a palette role")
		expect(wall.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV] != null, "wall carries its top height")
		expect(h._wall_material() != null, "material builds")
		var terrain: ShaderMaterial = h._terrain_material()
		expect_near(float(terrain.get_shader_parameter(&"contour_major")), h.contour_major_m * vs, 0.00001, "terrain major interval unchanged")
		expect(terrain.get_shader_parameter(&"rim_strength") == null or float(terrain.get_shader_parameter(&"rim_strength")) == 0.0, "terrain has no edge highlight")
	# The table does not follow the sub; panning rebuilds, standing still does not.
	table_holo.follow_sub = false
	await _frames(2)
	var wall: HoloCutWall = table_holo.cut_wall()
	var before: int = wall.rebuild_count
	await _frames(3)
	expect_eq(wall.rebuild_count, before, "no rebuild while nothing changed")
	table_holo.focus += Vector3(50, 0, 0)
	await _frames(2)
	expect(wall.rebuild_count > before, "pan rebuilds")
	var n: int = wall.rebuild_count
	table_holo.set_zoom(table_holo.meters_per_unit * 0.5)
	await _frames(2)
	expect(wall.rebuild_count > n, "zoom rebuilds")


func test_no_wall_without_relief() -> void:
	var h: HoloMap = HoloMap.new()
	h.relief = false
	h.show_network = false
	runner.add_child(h)
	expect(h.cut_wall() == null, "no wall for the tall volume")
	h.free()


func _inside_convex(poly: PackedVector2Array, p: Vector2) -> bool:
	var sign_f: float = 1.0 if HoloCutWall._signed_area(poly) >= 0.0 else -1.0
	for k: int in range(poly.size()):
		var a: Vector2 = poly[k]
		var b: Vector2 = poly[(k + 1) % poly.size()]
		if sign_f * (b - a).cross(p - a) < -0.0001:
			return false
	return true


func _rect(x0: float, z0: float, x1: float, z1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)])


func test_side_outline_follows_the_map_edge() -> void:
	var disp: PackedVector2Array = HoloMap.outline(0.5, 0.4, false, -0.55, 96)
	var map: PackedVector2Array = _rect(-0.2, -1.0, 1.0, 0.1)
	var o: PackedVector2Array = HoloCutWall.side_outline(disp, map, 0.05)
	expect(o.size() >= 3, "outline exists")
	var on_x_edge: int = 0
	var on_z_edge: int = 0
	for p: Vector2 in o:
		expect(_inside_convex(map, p), "inside the map")
		expect(_inside_convex(disp, p), "inside the display")
		if absf(p.x + 0.2) < 0.0001:
			on_x_edge += 1
		if absf(p.y - 0.1) < 0.0001:
			on_z_edge += 1
	expect(on_x_edge >= 3 and on_z_edge >= 3, "points along the map edge (corner inside the display)")
	_check_wall(o, "clipped")


func test_side_outline_whole_display_is_unchanged() -> void:
	var disp: PackedVector2Array = HoloMap.outline(0.6, 0.36, true, -0.55, 48)
	var o: PackedVector2Array = HoloCutWall.side_outline(disp, _rect(-5, -5, 5, 5), 0.0)
	expect_eq(o.size(), disp.size(), "same point count")
	for i: int in range(disp.size()):
		expect(o[i].is_equal_approx(disp[i]), "same point")
	expect_eq(HoloCutWall.side_outline(disp, _rect(3, 3, 4, 4), 0.0).size(), 0, "no overlap, no wall")


func test_side_outline_handles_clockwise_map() -> void:
	var disp: PackedVector2Array = HoloMap.outline(0.5, 0.4, false, -0.55, 96)
	var map: PackedVector2Array = _rect(-0.2, -1.0, 1.0, 0.1)
	map.reverse()
	var o: PackedVector2Array = HoloCutWall.side_outline(disp, map, 0.05)
	expect(o.size() >= 3, "clockwise map clips too")
	for p: Vector2 in o:
		expect(_inside_convex(map, p), "inside the map")


func test_walls_stay_inside_the_map_bounds_in_game() -> void:
	_look_at_territory()
	await _frames(4)
	for h: HoloMap in [table_holo, pilot_holo]:
		var poly: PackedVector2Array = h._map_poly_in_display()
		var wall: HoloCutWall = h.cut_wall()
		var v: PackedVector3Array = wall.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		if poly.size() == 0:
			continue
		for i: int in range(v.size()):
			expect(_inside_convex(poly, Vector2(v[i].x, v[i].z)), "wall vertex inside the map bounds")
