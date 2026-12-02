extends TestCase
## SubObstacle: hull containment, push-out, null safety, read-only.


func test_null_safe_without_a_sub() -> void:
	expect(SubObstacle.find(runner.get_tree()) == null, "no sub_frame group: null")


func test_reads_frame_and_never_writes_it() -> void:
	var frame: SubFrame = SubFrame.new()
	frame.add_to_group(&"sub_frame")
	runner.add_child(frame)
	frame.sub_transform = Transform3D(Basis.IDENTITY, Vector3(1, 2, 3))
	frame.sub_velocity = Vector3(0, 0, -4)
	var before: Transform3D = frame.sub_transform
	var o: SubObstacle = SubObstacle.find(runner.get_tree())
	expect(o != null, "found")
	expect(o.sub_transform() == before, "reads pose")
	expect(o.sub_velocity() == Vector3(0, 0, -4), "reads velocity")
	var m: AvoidanceModel = AvoidanceModel.new(AvoidanceTuning.new())
	for i: int in 30:
		m.step(Vector3(1, 2, 3), o.sub_transform(), o.sub_velocity(), 1.0 / 60.0, o)
		o.push_out(o.sub_transform(), Vector3(1, 2, 3))
	expect(frame.sub_transform == before, "pose unchanged")
	runner.remove_child(frame)
	frame.free()


func test_push_out_puts_points_outside() -> void:
	var o: SubObstacle = SubObstacle.new()
	var xf: Transform3D = Transform3D(Basis(Vector3.UP, 0.7), Vector3(10, -5, 4))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	for i: int in 100:
		var p: Vector3 = xf * Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-9, 9))
		var q: Vector3 = o.push_out(xf, p, 0.5)
		expect(not o.contains(xf, q, 0.5), "outside after push")
	var far: Vector3 = Vector3(100, 0, 0)
	expect(o.push_out(xf, far) == far, "outside points unchanged")
