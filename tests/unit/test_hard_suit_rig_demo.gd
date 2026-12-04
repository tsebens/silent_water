extends TestCase
## The hard suit rig demo: loads headless, bones move through the poses, keys 1 to 4 switch the crew slot.

const SCENE: String = "res://assets/models/equipment/hard_suit/hard_suit_rig_demo.tscn"


func _make() -> HardSuitRigDemo:
	var d: HardSuitRigDemo = (load(SCENE) as PackedScene).instantiate() as HardSuitRigDemo
	runner.add_child(d)
	return d


func test_loads_with_a_skeleton() -> void:
	var d: HardSuitRigDemo = _make()
	expect(d.skeleton != null, "the demo finds the suit's skeleton")
	expect(d.crew_slot != null, "the demo has a CrewSlot")
	d.queue_free()


func test_bones_move() -> void:
	var d: HardSuitRigDemo = _make()
	var moved: Dictionary = {}
	var steps: int = int((HardSuitRigDemo.BLEND_SECONDS + HardSuitRigDemo.HOLD_SECONDS) * HardSuitRigDemo.POSES.size() * 20.0)
	for i: int in steps:
		d.step(0.05)
		for b: int in d.skeleton.get_bone_count():
			if not d.skeleton.get_bone_pose_rotation(b).is_equal_approx(Quaternion.IDENTITY):
				moved[d.skeleton.get_bone_name(b)] = true
	for bone: String in ["upper_arm_L", "forearm_R", "thigh_L", "shin_R", "foot_L", "hand_R"]:
		expect(moved.has(bone), "%s moves in the cycle" % bone)
	d.queue_free()


func test_keys_switch_slots() -> void:
	var d: HardSuitRigDemo = _make()
	for n: int in range(1, 5):
		expect(d.handle_key(KEY_1 + n - 1), "key %d handled" % n)
		expect_eq(d.crew_slot.slot, n, "slot %d selected" % n)
		for l: Label3D in d.crew_slot.number_labels():
			expect_eq(l.text, str(n), "plate shows %d" % n)
	expect(not d.handle_key(KEY_5), "5 is not ours")
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	d.queue_free()
