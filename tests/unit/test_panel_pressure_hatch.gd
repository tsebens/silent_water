extends TestCase
## The generated round pressure hatch (docs/asset_process.md, brief #2004): PressureHatch on the root with its exports wired;
## the leaf is its own GLB at the hinge origin; the wheel opens the hatch in place and the lamps follow; reach and sight line hold.

const SCENE: String = "res://assets/models/panels/pressure_hatch/pressure_hatch.tscn"
const REACH_M: float = 1.1
const SHOULDER_DROP_M: float = 0.25


func _make() -> PressureHatch:
	var st: PressureHatch = (load(SCENE) as PackedScene).instantiate() as PressureHatch
	st.simulate_host = true
	runner.add_child(st)
	return st


func _turn(st: PressureHatch, to: float) -> void:
	st.wheel.begin_interaction()
	st.wheel.drive_to(to)
	st.wheel.end_interaction()
	st._process(100.0)


func _first_mesh(n: Node) -> MeshInstance3D:
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		if c is MeshInstance3D:
			return c as MeshInstance3D
		stack.append_array(c.get_children())
	return null


func test_wiring() -> void:
	var st: PressureHatch = _make()
	expect(st != null, "root is a PressureHatch")
	expect(st.leaf == st.get_node("Leaf"), "leaf is Leaf")
	expect(st.wheel == st.get_node("Leaf/Wheel") and st.wheel is Valve, "wheel is the Valve on the leaf")
	expect(st.wheel.wheel == st.get_node("Leaf/Wheel/Rim"), "the Valve turns its own wheel GLB")
	expect(st.closed_lamp == st.get_node("ClosedLamp") and st.open_lamp == st.get_node("OpenLamp"), "lamps wired")
	expect(st.emitter == st.get_node("Clank") and st.emitter.sound_type != null, "clank emitter with a sound type")
	expect_eq(st.hinge_side, 1, "hinge on the operator's left")
	expect_near(st.open_angle_deg, 100.0, 0.01, "opens about 100 degrees")
	expect(st.latched, "starts latched; the wheel unlatches it")
	st.queue_free()


func test_leaf_is_its_own_glb_at_the_hinge() -> void:
	var st: PressureHatch = _make()
	expect(st.get_node("Leaf/Body") != null and st.get_node("Leaf/Body") != st.get_node("Frame"), "the leaf body is its own instance")
	expect_near(st.leaf.position.x, -0.39, 0.001, "hinge axis at the leaf's left edge")
	expect_near(st.leaf.position.z, -0.012, 0.001, "leaf shut just behind the face")
	var body: MeshInstance3D = _first_mesh(st.get_node("Leaf/Body"))
	var b: AABB = body.get_aabb()
	expect(b.position.x > -0.02, "the leaf body extends from its origin toward +X")
	expect(b.end.z < 0.07, "the leaf body is within the leaf frame")
	st.queue_free()


func test_wheel_opens_and_closes_in_place_and_the_lamps_follow() -> void:
	var st: PressureHatch = _make()
	var green: IndicatorLamp = st.get_node("ClosedLamp") as IndicatorLamp
	var red: IndicatorLamp = st.get_node("OpenLamp") as IndicatorLamp
	expect(st.is_closed() and green.is_lit() and not red.is_lit(), "shut shows green")
	_turn(st, st.wheel.max_value)
	expect(st.is_open(), "wheel to the open end opens")
	expect_near(st.leaf.rotation_degrees.y, st.open_angle_deg, 0.01, "leaf at its open angle")
	var tip: Vector3 = st.leaf.transform * Vector3(0.78, 0.0, 0.0)    # the free edge
	expect(tip.z < -0.5, "free edge swings outward, to -Z (z %.2f)" % tip.z)
	expect(red.is_lit() and not green.is_lit(), "open shows red")
	_turn(st, st.wheel.min_value)
	expect(st.is_closed(), "wheel back closes")
	expect_near(st.leaf.rotation_degrees.y, 0.0, 0.01, "leaf shut")
	expect(green.is_lit() and not red.is_lit(), "shut shows green again")
	st.queue_free()


func test_in_reach_and_lamps_face_the_eye() -> void:
	var st: PressureHatch = _make()
	var eye: Vector3 = (st.get_node("OperatorEye") as Node3D).position
	expect_near(eye.z, 0.7, 0.001, "eye 0.7 m from the leaf")
	var shoulder: Vector3 = eye - Vector3(0.0, SHOULDER_DROP_M, 0.0)
	var spots: Array[Vector3] = [(st.get_node("Leaf/Wheel/Grab/Shape") as Node3D).global_position, st.wheel.global_position]
	for n: String in ["ClosedLamp", "OpenLamp"]:
		spots.append((st.get_node(n) as Node3D).global_position)
	for p: Vector3 in spots:
		expect(p.distance_to(shoulder) <= REACH_M, "%s within 1.1 m of the shoulder" % p)
	expect(st.wheel.global_position.distance_to(eye) <= REACH_M, "the wheel is within reach of the eye")
	for n: String in ["ClosedLamp", "OpenLamp"]:
		var lamp: Node3D = st.get_node(n) as Node3D
		var to_eye: Vector3 = (eye - lamp.global_position).normalized()
		var facing: Vector3 = lamp.global_transform.basis.z.normalized()
		expect(rad_to_deg(facing.angle_to(to_eye)) <= 70.0, "%s faces the eye" % n)
	# Sight line from the eye to the wheel hub: nothing on the way.
	var space: PhysicsDirectSpaceState3D = st.get_world_3d().direct_space_state
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(st.to_global(eye), st.wheel.global_position + Vector3(0.0, 0.0, 0.02), 2)
	var hit: Dictionary = space.intersect_ray(q)
	var blocker: Node = hit.get("collider") as Node
	expect(blocker == null or blocker.get_parent() is Valve, "line of sight to the wheel is clear (only its own grab box is hit)")
	st.queue_free()


func test_frame_is_in_front_of_the_mount_face() -> void:
	var st: PressureHatch = _make()
	var frame: MeshInstance3D = _first_mesh(st.get_node("Frame"))
	var b: AABB = frame.global_transform * frame.get_aabb()
	expect(b.position.z > -0.001, "the frame is all in front of the mount face")
	expect(b.size.y >= 0.88 - 0.001, "coaming at least 0.88 m across")
	st.queue_free()
