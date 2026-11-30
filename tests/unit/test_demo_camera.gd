extends TestCase
## The demo camera's maths, driven by injected input. No dependency on any addon.

const DEMO_CAMERA: PackedScene = preload("res://src/lab/demo_camera.tscn")
const DEMO_STAGE: PackedScene = preload("res://src/lab/demo_stage.tscn")


func _box_corners(center: Vector3, size: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for sx: float in [-0.5, 0.5]:
		for sy: float in [-0.5, 0.5]:
			for sz: float in [-0.5, 0.5]:
				out.append(center + Vector3(sx, sy, sz) * size)
	return out


func _all_seen(m: DemoCameraModel, size: float) -> bool:
	for c: Vector3 in _box_corners(m.focus, size):
		if not m.sees(c):
			return false
	return true


func test_default_view() -> void:
	for size: float in [0.05, 2.0, 300.0]:
		var focus: Vector3 = Vector3(1.0, 2.0, 3.0)
		var m: DemoCameraModel = DemoCameraModel.new(size, focus)
		expect_near(m.azimuth_deg, 45.0)
		expect_near(m.elevation_deg, 35.0)
		var to_focus: Vector3 = (focus - m.position()).normalized()
		var forward: Vector3 = -m.transform().basis.z
		expect(forward.dot(to_focus) > 0.9999, "looks at the focus")
		expect_near(atan2(m.position().x - focus.x, m.position().z - focus.z), deg_to_rad(45.0), 0.001)
		expect_near(asin((m.position().y - focus.y) / m.distance), deg_to_rad(35.0), 0.001)
		expect(_all_seen(m, size), "box of size %s inside the frustum" % size)
		expect(m.distance < size * 6.0, "and not framed tiny")


func test_box_fits_narrow_aspect() -> void:
	var m: DemoCameraModel = DemoCameraModel.new(2.0)
	m.set_aspect(0.5)
	m.reset()
	expect(_all_seen(m, 2.0))


func test_wasd_relative_to_heading() -> void:
	var m: DemoCameraModel = DemoCameraModel.new(2.0)
	m.step(0.5, Vector3(0, 0, 1), false)
	# Camera sits at +x,+z, so forward is toward -x,-z.
	expect(m.focus.x < 0.0 and m.focus.z < 0.0, "forward goes away from the camera")
	expect_near(m.focus.y, 0.0)
	expect_near(m.focus.x, m.focus.z, 0.0001)
	var m2: DemoCameraModel = DemoCameraModel.new(2.0)
	m2.step(0.5, Vector3(1, 0, 0), false)
	expect(m2.focus.x > 0.0 and m2.focus.z < 0.0, "right is +x,-z at 45 degrees")
	m2.azimuth_deg = 0.0
	m2.focus = Vector3.ZERO
	m2.step(0.5, Vector3(0, 0, 1), false)
	expect(m2.focus.z < 0.0 and absf(m2.focus.x) < 0.0001, "heading follows azimuth")


func test_shift_and_vertical() -> void:
	var slow: DemoCameraModel = DemoCameraModel.new(2.0)
	var fast: DemoCameraModel = DemoCameraModel.new(2.0)
	slow.step(0.1, Vector3(0, 0, 1), false)
	fast.step(0.1, Vector3(0, 0, 1), true)
	expect(fast.focus.length() > slow.focus.length() * 3.0, "shift is faster")
	var v: DemoCameraModel = DemoCameraModel.new(2.0)
	v.step(0.1, Vector3(0, 1, 0), false)
	expect(v.focus.y > 0.0 and absf(v.focus.x) < 0.0001, "up moves up")
	v.step(0.3, Vector3(0, -1, 0), false)
	expect(v.focus.y < 0.0, "down moves down")


func test_orbit_keeps_distance() -> void:
	var m: DemoCameraModel = DemoCameraModel.new(2.0, Vector3(0, 1, 0))
	var d: float = m.distance
	m.orbit(Vector2(120.0, -40.0))
	expect_near(m.position().distance_to(m.focus), d, 0.0001)
	expect(absf(m.azimuth_deg - 45.0) > 1.0, "azimuth changed")
	m.orbit(Vector2(0.0, 100000.0))
	expect(m.elevation_deg <= DemoCameraModel.MAX_ELEVATION_DEG)
	expect_near(m.position().distance_to(m.focus), d, 0.0001)


func test_zoom_clamped() -> void:
	var m: DemoCameraModel = DemoCameraModel.new(2.0)
	for i: int in range(200):
		m.zoom(1.0)
	expect_near(m.distance, m.min_distance())
	for i: int in range(400):
		m.zoom(-1.0)
	expect_near(m.distance, m.max_distance())


func test_pan_moves_camera_and_focus_together() -> void:
	var m: DemoCameraModel = DemoCameraModel.new(2.0)
	var offset: Vector3 = m.position() - m.focus
	var before: Vector3 = m.focus
	m.pan(Vector2(50.0, 20.0))
	expect(m.focus.distance_to(before) > 0.0, "focus moved")
	expect((m.position() - m.focus).distance_to(offset) < 0.0001, "camera moved with it")


func test_reset_and_projection_toggle() -> void:
	var m: DemoCameraModel = DemoCameraModel.new(2.0, Vector3(1, 0, 1))
	var start: Transform3D = m.transform()
	m.orbit(Vector2(30, 30))
	m.zoom(3.0)
	m.step(0.3, Vector3(1, 1, 1), true)
	m.reset()
	expect(m.transform().origin.distance_to(start.origin) < 0.0001, "reset restores position")
	expect_near(m.azimuth_deg, 45.0)
	expect_near(m.elevation_deg, 35.0)
	m.toggle_projection()
	expect(m.orthographic)
	expect(m.transform().origin.distance_to(start.origin) < 0.0001, "view unchanged by the toggle")
	expect(_all_seen(m, 2.0), "box still framed in orthographic")
	expect_near(m.ortho_size(), 2.0 * m.distance * tan(deg_to_rad(DemoCameraModel.FOV_DEG) * 0.5))
	m.toggle_projection()
	expect(not m.orthographic)


func test_scenes_load() -> void:
	var cam: Node = DEMO_CAMERA.instantiate()
	runner.add_child(cam)
	expect(cam is DemoCamera)
	var stage: Node = DEMO_STAGE.instantiate()
	runner.add_child(stage)
	expect(stage.get_node_or_null("Grid") != null, "grid built")
	cam.queue_free()
	stage.queue_free()
