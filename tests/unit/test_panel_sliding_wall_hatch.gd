extends TestCase
## The generated sliding wall hatch panel (docs/asset_process.md, brief #2006): a SlidingHatch with its leaf, latch lever,
## handle and both lamps wired; the leaf slides and stops at both ends, into the pocket on the side its handedness names;
## the lever and handle are within reach of the operator's shoulder and face the eye.

const SCENE: String = "res://assets/models/panels/sliding_wall_hatch/sliding_wall_hatch.tscn"
const REACH_M: float = 1.1
const SHOULDER_DROP_M: float = 0.25
const TRAVEL_M: float = 0.635


func _make() -> SlidingHatch:
	var h: SlidingHatch = (load(SCENE) as PackedScene).instantiate() as SlidingHatch
	h.simulate_host = true
	runner.add_child(h)
	return h


func _open(h: SlidingHatch, to: float) -> void:
	h.begin_interaction()
	h.drive_to(to)
	h.end_interaction()


## The union of the mesh bounds under a node, in the hatch's frame.
func _bounds(root: Node3D, under: Node3D) -> AABB:
	var out: AABB = AABB()
	var first: bool = true
	var stack: Array[Node] = [under]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		var mi: MeshInstance3D = c as MeshInstance3D
		if mi != null:
			var b: AABB = root.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
			out = b if first else out.merge(b)
			first = false
		stack.append_array(c.get_children())
	return out


func test_scene_wiring() -> void:
	var h: SlidingHatch = _make()
	expect(h.leaf == h.get_node("Leaf"), "leaf is the Leaf node")
	expect(h.latch_lever is SwitchLever and h.latch_lever == h.get_node("Latch"), "latch lever is the Latch SwitchLever")
	expect(h.emitter != null and h.emitter.sound_type != null, "a clank emitter with a sound type")
	expect_eq(h.emitter.sound_type.resource_path, "res://src/noise/sound_types/hatch_clank.tres", "the hatch clank")
	expect(h.closed_lamp == h.get_node("ClosedLamp") and h.open_lamp == h.get_node("OpenLamp"), "both lamps wired")
	expect(h.get_node("Leaf/Panel") != null, "the leaf is its own GLB")
	expect(h.get_node("Frame") != null and h.get_node("ClosedLamp").get_parent() == h, "frame and lamps are separate nodes")
	expect(h.get_node("Leaf/Grab") != null and h.get_node("Latch/Grab") != null, "handle and lever are grabbable")
	expect_near(h.travel_m, TRAVEL_M, 0.0001, "travel")
	expect(h.get_node("PocketRight").visible and not (h.get_node("PocketLeft") as Node3D).visible, "right pocket shown by default")
	expect(h.latched and h.is_closed(), "starts shut and latched")
	h.queue_free()


func test_leaf_slides_and_stops_at_both_ends() -> void:
	var h: SlidingHatch = _make()
	expect_near(h.leaf.position.x, 0.0, 0.0001, "shut")
	_open(h, 1.0)
	expect_near(h.leaf.position.x, 0.0, 0.0001, "latched: it does not move")
	expect(h.request_latch(false), "unlatched")
	expect_near((h.latch_lever as Interactable).get_value(), 1.0, 0.0001, "the lever sits at its unlatched end")
	_open(h, 0.5)
	expect_near(h.leaf.position.x, TRAVEL_M * 0.5, 0.0001, "halfway")
	_open(h, 1.0)
	expect(h.is_open(), "open")
	expect_near(h.leaf.position.x, TRAVEL_M, 0.0001, "full travel")
	_open(h, 2.0)
	expect_near(h.leaf.position.x, TRAVEL_M, 0.0001, "stops at the open end")
	_open(h, 0.0)
	expect(h.is_closed(), "shut")
	expect_near(h.leaf.position.x, 0.0, 0.0001, "back to the shut pose")
	_open(h, -1.0)
	expect_near(h.leaf.position.x, 0.0, 0.0001, "stops at the shut end")
	h.queue_free()


func test_lamps_follow_the_open_state() -> void:
	var h: SlidingHatch = _make()
	var green: IndicatorLamp = h.get_node("ClosedLamp") as IndicatorLamp
	var red: IndicatorLamp = h.get_node("OpenLamp") as IndicatorLamp
	expect(green.is_lit() and not red.is_lit(), "shut: green lit, red dark")
	h.request_latch(false)
	_open(h, 1.0)
	expect(red.is_lit() and not green.is_lit(), "open: red lit, green dark")
	_open(h, 0.0)
	expect(green.is_lit() and not red.is_lit(), "shut again: green lit")
	h.queue_free()


func test_handedness_opens_into_the_pocket_side() -> void:
	for hand: int in [1, -1]:
		var h: SlidingHatch = (load(SCENE) as PackedScene).instantiate() as SlidingHatch
		h.simulate_host = true
		h.handedness = hand
		(h.get_node("PocketRight") as Node3D).visible = hand == 1
		(h.get_node("PocketLeft") as Node3D).visible = hand == -1
		runner.add_child(h)
		h.request_latch(false)
		_open(h, 1.0)
		var leaf_b: AABB = _bounds(h, h.leaf)
		var pocket: Node3D = h.get_node("PocketRight" if hand == 1 else "PocketLeft") as Node3D
		var pocket_b: AABB = _bounds(h, pocket)
		expect(pocket.visible, "the pocket on the open side is shown (hand %d)" % hand)
		# The pocket's mouth is open toward the opening, so only its far end, height and depth bound the leaf.
		var far_leaf: float = leaf_b.end.x if hand == 1 else -leaf_b.position.x
		var far_pocket: float = pocket_b.end.x if hand == 1 else -pocket_b.position.x
		expect(far_leaf <= far_pocket, "hand %d: the open leaf ends inside its pocket (%.3f of %.3f)" % [hand, far_leaf, far_pocket])
		expect(leaf_b.position.y >= pocket_b.position.y and leaf_b.end.y <= pocket_b.end.y
				and leaf_b.position.z >= pocket_b.position.z and leaf_b.end.z <= pocket_b.end.z,
				"hand %d: the open leaf lies within the pocket's height and depth" % hand)
		var opening_edge: float = 0.305
		expect(absf(leaf_b.get_center().x) - leaf_b.size.x * 0.5 >= opening_edge - 0.0005, "hand %d: the open leaf clears the opening" % hand)
		expect(signf(leaf_b.get_center().x) == float(hand), "hand %d: slid toward its own side" % hand)
		_open(h, 0.0)
		var shut: AABB = _bounds(h, h.leaf)
		var frame_b: AABB = _bounds(h, h.get_node("Frame") as Node3D)
		expect(shut.position.x <= -0.305 and shut.end.x >= 0.305 and shut.position.y <= -0.555 and shut.end.y >= 0.555,
				"hand %d: shut, the leaf covers the opening" % hand)
		expect(frame_b.position.z > -0.001 and shut.position.z > -0.001, "nothing behind the mount face")
		h.queue_free()


func test_reach_and_sight_from_the_operator() -> void:
	var h: SlidingHatch = _make()
	var eye: Vector3 = (h.get_node("OperatorEye") as Node3D).position
	var shoulder: Vector3 = eye - Vector3(0.0, SHOULDER_DROP_M, 0.0)
	expect(eye.is_equal_approx(Vector3(0.0, 0.35, 0.5)), "operator eye at (0, 0.35, 0.5)")
	var lever: SwitchLever = h.latch_lever as SwitchLever
	var arm: Node3D = h.get_node("Latch/Pivot/Arm") as Node3D
	for end: float in [lever.min_value, lever.max_value]:
		lever.host_set_value(end)
		for m: MeshInstance3D in _meshes(arm):
			var p: Vector3 = h.global_transform.affine_inverse() * (m.global_transform * m.get_aabb().get_center())
			expect(p.distance_to(shoulder) <= REACH_M, "lever at %s within 1.1 m of the shoulder (%s)" % [end, p])
			expect(eye.z > p.z, "the lever faces the eye")
	var anchor: Node3D = h.get_node("Leaf/HandleAnchor") as Node3D
	h.request_latch(false)
	for to: float in [0.0, 1.0]:
		_open(h, to)
		var hp: Vector3 = h.global_transform.affine_inverse() * anchor.global_position
		expect(hp.distance_to(shoulder) <= REACH_M, "handle within 1.1 m of the shoulder at %s (%.3f)" % [to, hp.distance_to(shoulder)])
		var v: Vector3 = (eye - hp).normalized()
		expect(rad_to_deg(acos(v.z)) <= 70.0, "handle faces the eye within 70 degrees")
	h.queue_free()


func test_latch_lever_latches_and_frees() -> void:
	var h: SlidingHatch = _make()
	var lever: SwitchLever = h.latch_lever as SwitchLever
	lever.begin_interaction()
	lever.click_action()
	lever.end_interaction()
	expect(not h.latched, "throwing the lever up unlatches")
	_open(h, 1.0)
	expect(not h.request_latch(true), "cannot latch while open")
	_open(h, 0.0)
	expect(h.request_latch(true), "latches when shut")
	expect_near(lever.get_value(), lever.min_value, 0.0001, "and the lever drops to its latched end")
	h.queue_free()


func _meshes(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		if c is MeshInstance3D:
			out.append(c as MeshInstance3D)
		stack.append_array(c.get_children())
	return out
