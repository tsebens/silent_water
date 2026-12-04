extends TestCase
## The generated capsule hinged wall hatch (docs/asset_process.md, brief #2005), both handednesses: HingedHatch on the root with
## its exports wired; the lever opens and closes it; the lamps follow; grab boxes are apart; the lamps face the eye.

const SCENES: Dictionary = {
	"left": "res://assets/models/panels/capsule_wall_hatch/capsule_wall_hatch_left.tscn",
	"right": "res://assets/models/panels/capsule_wall_hatch/capsule_wall_hatch_right.tscn",
}
const REACH_M: float = 1.1
const SHOULDER_DROP_M: float = 0.25


func _make(side: String) -> HingedHatch:
	var st: HingedHatch = (load(SCENES[side]) as PackedScene).instantiate() as HingedHatch
	st.simulate_host = true
	runner.add_child(st)
	return st


func _lever_throw(st: HingedHatch, on: bool) -> void:
	var lever: SwitchLever = st.lever
	lever.begin_interaction()
	lever.drive_to(lever.max_value if on else lever.min_value)
	lever.end_interaction()
	st._process(100.0)


func test_wiring() -> void:
	for side: String in SCENES:
		var st: HingedHatch = _make(side)
		expect(st != null, "%s: root is a HingedHatch" % side)
		expect(st.leaf == st.get_node("Leaf"), "%s: leaf is Leaf" % side)
		expect(st.lever == st.get_node("Leaf/PrimeLever") and st.lever is SwitchLever, "%s: lever is the PrimeLever on the leaf" % side)
		expect(st.closed_lamp == st.get_node("ClosedLamp") and st.open_lamp == st.get_node("OpenLamp"), "%s: lamps wired" % side)
		expect(st.emitter == st.get_node("Clank") and st.emitter.sound_type != null, "%s: clank emitter with a sound type" % side)
		expect_eq(st.hinge_side, 1 if side == "left" else -1, "%s: hinge side" % side)
		expect(st.open_angle_deg >= 95.0, "%s: opens at least 95 degrees" % side)
		expect(not st.latched, "%s: starts unlatched so the lever works it" % side)
		st.queue_free()


func test_hinge_is_on_the_named_side_and_the_leaf_swings_into_the_room() -> void:
	for side: String in SCENES:
		var st: HingedHatch = _make(side)
		var sgn: float = -1.0 if side == "left" else 1.0
		expect_near(st.leaf.position.x, sgn * 0.32, 0.001, "%s: hinge axis beside the opening" % side)
		_lever_throw(st, true)
		var tip: Vector3 = st.leaf.transform * Vector3(-sgn * 0.6, 0.0, 0.0)    # a point on the free edge
		expect(tip.z < -0.5, "%s: free edge swings away from the operator (z %.2f)" % [side, tip.z])
		expect(tip.x * sgn > 0.0, "%s: free edge ends on the hinge side of the centre" % side)
		st.queue_free()


func test_lever_opens_and_closes_and_the_lamps_follow() -> void:
	for side: String in SCENES:
		var st: HingedHatch = _make(side)
		var green: IndicatorLamp = st.get_node("ClosedLamp") as IndicatorLamp
		var red: IndicatorLamp = st.get_node("OpenLamp") as IndicatorLamp
		expect(st.is_closed() and green.is_lit() and not red.is_lit(), "%s: shut shows green" % side)
		_lever_throw(st, true)
		expect(st.is_open(), "%s: lever on opens" % side)
		expect_near(absf(st.leaf.rotation_degrees.y), st.open_angle_deg, 0.01, "%s: leaf at its open angle" % side)
		expect(red.is_lit() and not green.is_lit(), "%s: open shows red" % side)
		_lever_throw(st, false)
		expect(st.is_closed(), "%s: lever off closes" % side)
		expect_near(st.leaf.rotation_degrees.y, 0.0, 0.01, "%s: leaf shut" % side)
		expect(green.is_lit() and not red.is_lit(), "%s: shut shows green again" % side)
		st.queue_free()


func _grab_box(body: Node) -> AABB:
	var cs: CollisionShape3D = body.get_node("Shape") as CollisionShape3D
	var sh: BoxShape3D = cs.shape as BoxShape3D
	var xf: Transform3D = (body as Node3D).global_transform * cs.transform
	return xf * AABB(-sh.size / 2.0, sh.size)


func test_grab_boxes_are_apart() -> void:
	for side: String in SCENES:
		var st: HingedHatch = _make(side)
		var handle: AABB = _grab_box(st.get_node("Leaf/Handle/Grab"))
		var lever: Node = st.lever.get_node_or_null("Grab")
		expect(lever != null, "%s: lever has a grab box" % side)
		var lb: AABB = _grab_box(lever)
		expect(not handle.intersects(lb), "%s: handle and lever grab boxes do not overlap" % side)
		st.queue_free()


func test_in_reach_and_lamps_face_the_eye() -> void:
	for side: String in SCENES:
		var st: HingedHatch = _make(side)
		var eye: Vector3 = (st.get_node("OperatorEye") as Node3D).position
		var shoulder: Vector3 = eye - Vector3(0.0, SHOULDER_DROP_M, 0.0)
		var spots: Array[Vector3] = [st.lever.global_position, st.get_node("Leaf/Handle/Grab").global_position]
		spots.append((st.get_node("Leaf/Handle/Grab/Shape") as Node3D).global_position)
		for n: String in ["ClosedLamp", "OpenLamp"]:
			spots.append((st.get_node(n) as Node3D).global_position)
		for p: Vector3 in spots:
			expect(p.distance_to(shoulder) <= REACH_M, "%s: %s within 1.1 m of the shoulder" % [side, p])
		var arm: Node3D = st.lever.get_node("Pivot/Arm") as Node3D
		expect(arm.global_position.distance_to(shoulder) <= REACH_M, "%s: lever grip within reach" % side)
		for n: String in ["ClosedLamp", "OpenLamp"]:
			var lamp: Node3D = st.get_node(n) as Node3D
			var to_eye: Vector3 = (eye - lamp.global_position).normalized()
			var facing: Vector3 = lamp.global_transform.basis.z.normalized()
			expect(rad_to_deg(facing.angle_to(to_eye)) <= 70.0, "%s: %s faces the eye" % [side, n])
		st.queue_free()


func test_frame_is_in_front_of_the_wall_face() -> void:
	for side: String in SCENES:
		var st: HingedHatch = _make(side)
		var frame: MeshInstance3D = _first_mesh(st.get_node("Frame"))
		var b: AABB = frame.global_transform * frame.get_aabb()
		expect(b.position.z > -0.001, "%s: the frame is all in front of the wall face" % side)
		expect_near(b.size.y, 1.36, 0.01, "%s: frame 1.36 m tall" % side)
		st.queue_free()


func _first_mesh(n: Node) -> MeshInstance3D:
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		if c is MeshInstance3D:
			return c as MeshInstance3D
		stack.append_array(c.get_children())
	return null


func _meshes(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D:
		out.append(n as MeshInstance3D)
	for c: Node in n.get_children():
		_meshes(c, out)


## M13.32: the hatch's frame and leaf are on the baked route: each GLB has its normal, AO and edge maps beside it, and
## every role surface is a MaterialInstance carrying them.
func test_baked_maps_and_material_instances() -> void:
	var dir: String = "res://assets/models/panels/capsule_wall_hatch/"
	for side: String in SCENES:
		for part: String in ["frame", "leaf"]:
			var stem: String = "%s/capsule_wall_hatch_%s_%s" % [dir.trim_suffix("/"), side, part]
			for kind: String in ["normal", "ao", "edges"]:
				expect(ResourceLoader.exists("%s_%s.png" % [stem, kind]), "%s %s: %s map exists" % [side, part, kind])
		var st: HingedHatch = _make(side)
		for body: String in ["Frame", "Leaf/Body"]:
			var meshes: Array[MeshInstance3D] = []
			_meshes(st.get_node(body), meshes)
			expect(not meshes.is_empty(), "%s %s: has meshes" % [side, body])
			for mi: MeshInstance3D in meshes:
				for i: int in mi.mesh.get_surface_count():
					expect(mi.mesh.surface_get_material(i) is MaterialInstance, "%s %s surface %d is a MaterialInstance" % [side, body, i])
		st.queue_free()
