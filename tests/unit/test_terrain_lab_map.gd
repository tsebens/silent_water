extends TestCase
## Terrain Lab map view: the mesh builder, the default-view maths, the fly-camera model and the view's stale and
## new-output handling.


func _grid() -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(4, 3, 10.0)
	for j: int in 3:
		for i: int in 4:
			g.set_cell(i, j, -100.0 + 5.0 * i)  # a ramp rising along +x: slope 0.5
	return g


func test_one_vertex_per_cell_at_the_right_place() -> void:
	var g: TerrainGrid = _grid()
	var arr: Array = TerrainLabMesh.build_arrays(g, Color.WHITE, Color.BLACK)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	expect_eq(v.size(), 12)
	for j: int in 3:
		for i: int in 4:
			var p: Vector3 = v[g.index(i, j)]
			expect_eq(p, Vector3(g.x_of(i), g.get_cell(i, j), g.z_of(j)))
	expect_eq((arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size(), 3 * 2 * 6)


func test_normals_follow_the_slope_and_flat_is_up() -> void:
	var n: Vector3 = TerrainLabMesh.normal_at(_grid(), 1, 1)
	expect_near(n.length(), 1.0, 0.0001)
	expect_near(n.x, -0.5 / sqrt(1.25), 0.0001)
	expect_near(n.z, 0.0, 0.0001)
	var flat: TerrainGrid = TerrainGrid.create(3, 3, 10.0, -50.0)
	expect_eq(TerrainLabMesh.normal_at(flat, 1, 1), Vector3.UP)


func test_triangles_face_up_and_tint_runs_shallow_to_deep() -> void:
	var g: TerrainGrid = _grid()
	var arr: Array = TerrainLabMesh.build_arrays(g, Color.WHITE, Color.BLACK)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	for t: int in idx.size() / 3:
		var i0: int = idx[t * 3]
		var cross: Vector3 = (v[idx[t * 3 + 1]] - v[i0]).cross(v[idx[t * 3 + 2]] - v[i0])
		# Clockwise from above is Godot's front face: the RH normal points down.
		expect(cross.y < 0.0, "triangle %d is clockwise from above" % t)
		expect(cross.dot(nrm[i0]) < 0.0, "triangle %d winding opposes the vertex normal" % t)
	var c: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	expect_eq(c[g.index(3, 0)], Color.WHITE)  # highest = shallowest
	expect_eq(c[g.index(0, 0)], Color.BLACK)
	expect(TerrainLabMesh.build(_grid()).get_surface_count() == 1, "mesh has a surface")


func test_default_view_on_corner_line_looking_at_centre_and_fits() -> void:
	for size: Vector2 in [Vector2(100, 100), Vector2(2000, 1500), Vector2(500, 3000)]:
		var v: Dictionary = TerrainLabFlyCamera.default_view(size.x, size.y, -400.0, -20.0, 60.0, 16.0 / 9.0)
		var pos: Vector3 = v["position"]
		var tgt: Vector3 = v["target"]
		var corner: Vector2 = Vector2(size.x, size.y).normalized()
		var flat: Vector2 = Vector2(pos.x, pos.z).normalized()
		expect_near(flat.dot(corner), 1.0, 0.0001)
		expect(pos.y > tgt.y, "camera is above the centre")
		expect_near(tgt.x, 0.0, 0.0001)
		expect_near(tgt.z, 0.0, 0.0001)
		expect(TerrainLabFlyCamera.box_fits(pos, tgt, size.x, size.y, -400.0, -20.0, 60.0, 16.0 / 9.0),
			"whole map in frame for %s" % size)
		# And the model ends up looking at the centre.
		var m: TerrainLabFlyCamera = TerrainLabFlyCamera.new()
		m.snap_default(size.x, size.y, -400.0, -20.0, 60.0, 16.0 / 9.0)
		var fwd: Vector3 = -m.basis().z
		expect_near(fwd.dot((tgt - m.position).normalized()), 1.0, 0.0001)


func test_fly_camera_needs_the_look_button() -> void:
	var m: TerrainLabFlyCamera = TerrainLabFlyCamera.new()
	m.step(1.0, Vector3(0, 0, 1), false)
	m.look(Vector2(100, 50))
	expect_eq(m.position, Vector3.ZERO)
	expect_eq(m.yaw, 0.0)
	m.set_look_held(true)
	m.step(1.0, Vector3(0, 0, 1), false)
	expect_near(m.position.z, -TerrainLabFlyCamera.SPEED, 0.001)  # forward is -z at yaw 0
	var slow: float = m.position.length()
	m.position = Vector3.ZERO
	m.step(1.0, Vector3(0, 0, 1), true)
	expect_near(m.position.length(), slow * TerrainLabFlyCamera.FAST_FACTOR, 0.001)
	m.look(Vector2(100, 50))
	expect(m.yaw < 0.0 and m.pitch < 0.0, "mouse right turns right, mouse down looks down")
	m.look(Vector2(0, -100000))
	expect(m.pitch <= TerrainLabFlyCamera.MAX_PITCH, "pitch clamped")


func _out(w: int, l: int) -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(w, l, 30.0, -100.0)
	return out


func test_first_output_snaps() -> void:
	var view: TerrainLabMapView = TerrainLabMapView.new()
	runner.add_child(view)
	var before: Vector3 = view.camera_model.position
	view.show_output(_out(20, 20))
	expect(view.camera_model.position != before, "the first map snaps to the default view")
	view.free()


func test_second_output_of_the_same_size_keeps_the_camera() -> void:
	var view: TerrainLabMapView = TerrainLabMapView.new()
	runner.add_child(view)
	view.show_output(_out(20, 20))
	var home: Vector3 = view.orbit_model.position()
	view.orbit_model.pivot += Vector3(5, 5, 5)
	var moved: Vector3 = view.orbit_model.position()
	view.set_stale(true)
	expect(view.stale, "marked stale")
	expect_eq(view.orbit_model.position(), moved)
	view.show_output(_out(20, 20))
	expect(not view.stale, "fresh again")
	expect_eq(view.orbit_model.position(), moved)
	expect(moved != home, "the camera had moved")
	view.snap_to_default()
	expect_eq(view.orbit_model.position(), home)
	view.free()


func test_output_of_a_different_size_snaps() -> void:
	var view: TerrainLabMapView = TerrainLabMapView.new()
	runner.add_child(view)
	view.show_output(_out(20, 20))
	var small: Vector3 = view.orbit_model.position()
	view.orbit_model.pivot += Vector3(5, 5, 5)
	view.show_output(_out(40, 40))
	expect(view.orbit_model.position() != small and view.orbit_model.position() != small + Vector3(5, 5, 5), "snapped to the new map's default view")
	var fresh: TerrainLabMapView = TerrainLabMapView.new()
	runner.add_child(fresh)
	fresh.show_output(_out(40, 40))
	expect_eq(view.orbit_model.position(), fresh.orbit_model.position())
	view.free()
	fresh.free()


func test_map_view_starts_in_orbit_and_tab_swaps_without_a_jump() -> void:
	var view: TerrainLabMapView = TerrainLabMapView.new()
	expect(view.orbit_mode, "starts in orbit mode")
	var out: TerrainOutput = TerrainOutput.new()
	out.height = _grid()
	view.show_output(out)
	var t: Transform3D = view.orbit_model.transform()
	view.toggle_camera_mode()
	expect(not view.orbit_mode, "tab flies")
	expect(view.camera_model.transform().is_equal_approx(t), "fly view equals the orbit view")
	view.toggle_camera_mode()
	expect(view.orbit_model.transform().is_equal_approx(t), "back to orbit, unchanged")
	view.free()


func test_full_build_layer_builds_the_dive_into_the_view_and_frees_it() -> void:
	var m: TerrainLabConfigModel = TerrainLabConfigModel.new("user://terrain_lab_map_full_build_dir")
	m.load_placeholder_stations()
	m.preset.cell_m = 40.0  # coarse: the suite is near its time limit
	var cfg: TerrainConfiguration = m.snapshot()
	var out: TerrainOutput = TerrainGenerator.generate(cfg.preset, cfg.stations, cfg.rules, cfg.seed_value, cfg.network)
	var view: TerrainLabMapView = TerrainLabMapView.new()
	runner.add_child(view)
	view.show_output(out, cfg)
	expect(view.dive == null, "off by default: no build")
	view.layers.set_on(TerrainLabLayerModel.FULL_BUILD, true)
	view.refresh_full_build()
	expect(view.dive != null and view.dive.site != null, "the layer builds the dive")
	expect(view.dive.site.detail_progress().y > 0, "its detail fill has begun")
	expect(not view._mesh_instance.visible, "the macro mesh hides under the build's own ground")
	expect_eq(view.dive.site.decoration_radius, 0.0, "no decoration while the decorations layer is off")
	view.layers.set_on(TerrainLabLayerModel.DECORATIONS, true)
	view.refresh_full_build()
	expect(view.dive.site.decoration_radius > 0.0, "decoration follows its layer")
	var first: TerrainLabDiveBuild = view.dive
	view.show_output(out, cfg)
	expect(view.dive != null and view.dive != first, "a new map replaces the build")
	view.layers.set_on(TerrainLabLayerModel.FULL_BUILD, false)
	view.refresh_full_build()
	expect(view.dive == null, "off frees it")
	expect(view._mesh_instance.visible, "and the macro mesh comes back")
	view.free()


func test_full_build_needs_the_runs_configuration() -> void:
	var view: TerrainLabMapView = TerrainLabMapView.new()
	runner.add_child(view)
	view.layers.set_on(TerrainLabLayerModel.FULL_BUILD, true)
	view.show_output(_out(20, 20))
	expect(view.dive == null, "no configuration, no build (and no error)")
	view.free()
