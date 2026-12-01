extends TestCase
## Terrain Lab orbit camera model: orbit, pan, zoom, pivot from a hit point, and the swap with the fly camera.


func _cam() -> TerrainLabOrbitCamera:
	var c: TerrainLabOrbitCamera = TerrainLabOrbitCamera.new()
	c.pivot = Vector3(10, -50, 20)
	c.distance = 200.0
	c.yaw = 0.4
	c.pitch = -0.6
	return c


func test_orbit_keeps_distance_to_pivot() -> void:
	var c: TerrainLabOrbitCamera = _cam()
	c.orbit(Vector2(50, 30))
	expect_near(c.position().distance_to(c.pivot), 200.0, 0.001)
	expect_near(c.yaw, 0.4 - 50.0 * TerrainLabOrbitCamera.ORBIT_SENSITIVITY, 0.0001)
	c.orbit(Vector2(0, -100000))
	expect(c.pitch <= TerrainLabOrbitCamera.MAX_PITCH, "pitch clamped")
	# the pivot stays in front of the camera's centre
	var fwd: Vector3 = -c.basis().z
	expect_near((c.pivot - c.position()).normalized().dot(fwd), 1.0, 0.0001)


func test_pan_moves_pivot_in_view_plane() -> void:
	var c: TerrainLabOrbitCamera = _cam()
	var before: Vector3 = c.pivot
	var pos: Vector3 = c.position()
	c.pan(Vector2(20, 0), 60.0, 500.0)
	var d: Vector3 = c.pivot - before
	expect_near(d.dot(-c.basis().z), 0.0, 0.0001)
	expect(d.dot(-c.basis().x) > 0.0, "dragging right moves the scene right")
	expect_near(c.distance, 200.0, 0.0001)
	expect_near((c.position() - pos).length(), d.length(), 0.001)


func test_zoom_moves_toward_pivot() -> void:
	var c: TerrainLabOrbitCamera = _cam()
	var before: float = c.position().distance_to(c.pivot)
	c.zoom(1.0)
	expect_near(c.distance, before * TerrainLabOrbitCamera.ZOOM_FACTOR, 0.001)
	expect_near(c.position().distance_to(c.pivot), c.distance, 0.001)
	c.zoom(-100.0)
	expect(c.distance <= TerrainLabOrbitCamera.MAX_DISTANCE, "distance clamped")
	c.zoom(10000.0)
	expect_near(c.distance, TerrainLabOrbitCamera.MIN_DISTANCE, 0.0001)


func test_set_pivot_from_hit_point() -> void:
	var c: TerrainLabOrbitCamera = _cam()
	var pos: Vector3 = c.position()
	var hit: Vector3 = Vector3(100, -300, -40)
	c.set_pivot(hit)
	expect_eq(c.pivot.distance_to(hit) < 0.01, true)
	expect_near(c.position().distance_to(pos), 0.0, 0.01)
	expect_near(c.distance, pos.distance_to(hit), 0.01)


func test_swap_orbit_fly_orbit_does_not_move() -> void:
	var c: TerrainLabOrbitCamera = _cam()
	var fly: TerrainLabFlyCamera = TerrainLabFlyCamera.new()
	var t: Transform3D = c.transform()
	c.apply_to(fly)
	expect(fly.transform().is_equal_approx(t), "fly takes the orbit view")
	c.adopt(fly)
	expect(c.transform().is_equal_approx(t), "orbit again is unchanged")
	expect_near(c.distance, 200.0, 0.0001)


func test_swap_fly_orbit_fly_does_not_move() -> void:
	var fly: TerrainLabFlyCamera = TerrainLabFlyCamera.new()
	fly.position = Vector3(5, 80, -30)
	fly.yaw = -1.1
	fly.pitch = -0.3
	var t: Transform3D = fly.transform()
	var c: TerrainLabOrbitCamera = TerrainLabOrbitCamera.new()
	c.adopt(fly)
	expect(c.transform().is_equal_approx(t), "orbit takes the fly view")
	c.apply_to(fly)
	expect(fly.transform().is_equal_approx(t), "fly again is unchanged")


func test_fly_keys_unchanged() -> void:
	var fly: TerrainLabFlyCamera = TerrainLabFlyCamera.new()
	fly.set_look_held(true)
	fly.step(1.0, Vector3(0, 1, 0), false)
	expect(fly.position.y > 0.0, "up (E) rises")
	fly.step(1.0, Vector3(0, -1, 0), false)
	expect_near(fly.position.y, 0.0, 0.001)
