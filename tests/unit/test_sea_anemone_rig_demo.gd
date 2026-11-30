extends TestCase
## The sea anemone rig demo: loads, moves the bones, keys 1/2/3 set the current, Space withdraws, and cadkit leaves it alone.

const DIR: String = "res://assets/models/organics/sea_anemone/"
const SCENE: String = DIR + "sea_anemone_rig_demo.tscn"


func _make() -> SeaAnemoneRigDemo:
	var d: SeaAnemoneRigDemo = (load(SCENE) as PackedScene).instantiate() as SeaAnemoneRigDemo
	runner.add_child(d)
	return d


func _key(code: Key) -> InputEventKey:
	var e: InputEventKey = InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e


func test_strength_keys() -> void:
	expect_near(SeaAnemoneRigDemo.strength_for_key(KEY_1), 0.25)
	expect_near(SeaAnemoneRigDemo.strength_for_key(KEY_2), 0.6)
	expect_near(SeaAnemoneRigDemo.strength_for_key(KEY_3), 1.0)
	expect(SeaAnemoneRigDemo.strength_for_key(KEY_4) < 0.0, "other keys are not strengths")


func test_injected_keys_set_current_and_withdraw() -> void:
	var d: SeaAnemoneRigDemo = _make()
	d._unhandled_input(_key(KEY_3))
	expect_near(d.strength, 1.0)
	d._unhandled_input(_key(KEY_1))
	expect_near(d.strength, 0.25)
	expect_near(d.swayer.withdraw_amount(), 0.0)
	d._unhandled_input(_key(KEY_SPACE))
	d.swayer.advance(0.5)
	expect(d.swayer.withdraw_amount() > 0.0, "space withdraws")
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	d.free()


func test_loads_and_moves_bones() -> void:
	var d: SeaAnemoneRigDemo = _make()
	expect(d.swayer.ready_ok, "every bone found")
	var skel: Skeleton3D = d.swayer.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var i: int = skel.find_bone("s1_0")
	d.swayer.pose()
	var before: Quaternion = skel.get_bone_pose_rotation(i)
	d._process(0.5)
	d.swayer.advance(0.5)
	d.swayer.pose()
	expect(skel.get_bone_pose_rotation(i) != before, "bones moved")
	d.free()


func test_demo_is_hand_made() -> void:
	expect(FileAccess.file_exists(DIR + "sea_anemone_rig_demo.tscn"), "demo scene present")
	expect(FileAccess.file_exists(DIR + "sea_anemone_rig_demo.gd"), "demo script present")
	var yaml: String = FileAccess.get_file_as_string(DIR + "component.yaml")
	expect(yaml.find("rig_demo") < 0, "demo not listed in component.yaml")
