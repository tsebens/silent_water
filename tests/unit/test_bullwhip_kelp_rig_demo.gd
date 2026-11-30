extends TestCase
## The bullwhip kelp rig demo: loads, moves the bones, keys 1/2/3 set the current, and cadkit leaves it alone.

const DIR: String = "res://assets/models/organics/bullwhip_kelp/"
const SCENE: String = DIR + "bullwhip_kelp_rig_demo.tscn"


func _make() -> BullwhipKelpRigDemo:
	var d: BullwhipKelpRigDemo = (load(SCENE) as PackedScene).instantiate() as BullwhipKelpRigDemo
	runner.add_child(d)
	return d


func _key(code: Key) -> InputEventKey:
	var e: InputEventKey = InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e


func test_strength_keys() -> void:
	expect_near(BullwhipKelpRigDemo.strength_for_key(KEY_1), 0.25)
	expect_near(BullwhipKelpRigDemo.strength_for_key(KEY_2), 0.6)
	expect_near(BullwhipKelpRigDemo.strength_for_key(KEY_3), 1.0)
	expect(BullwhipKelpRigDemo.strength_for_key(KEY_4) < 0.0, "other keys are not strengths")


func test_injected_keys_set_current() -> void:
	var d: BullwhipKelpRigDemo = _make()
	d._unhandled_input(_key(KEY_3))
	expect_near(d.strength, 1.0)
	d._unhandled_input(_key(KEY_1))
	expect_near(d.strength, 0.25)
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	d.free()


func test_uses_shared_camera_and_stage() -> void:
	var d: BullwhipKelpRigDemo = _make()
	expect(d.get_node_or_null("DemoStage") != null, "demo stage present")
	expect(d.get_node_or_null("DemoCamera") != null, "demo camera present")
	d.free()


func test_loads_and_moves_bones() -> void:
	var d: BullwhipKelpRigDemo = _make()
	expect(d.sway.ready_ok, "every bone found")
	expect(d.sway.skel != null, "skeleton found")
	var i: int = d.sway.skel.find_bone("s0_2")
	d.sway.pose()
	var before: Quaternion = d.sway.skel.get_bone_pose_rotation(i)
	d._process(0.5)
	d.sway.advance(0.5)
	d.sway.pose()
	expect(d.sway.skel.get_bone_pose_rotation(i) != before, "bones moved")
	d.free()


func test_demo_is_hand_made() -> void:
	expect(FileAccess.file_exists(DIR + "bullwhip_kelp_rig_demo.tscn"), "demo scene present")
	expect(FileAccess.file_exists(DIR + "bullwhip_kelp_rig_demo.gd"), "demo script present")
	var yaml: String = FileAccess.get_file_as_string(DIR + "component.yaml")
	expect(yaml.find("rig_demo") < 0, "demo not listed in component.yaml")
