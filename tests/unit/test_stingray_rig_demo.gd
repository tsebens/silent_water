extends TestCase
## The stingray rig demo: loads, moves the bones, and keys 1/2/3 map to speed.

const SCENE: String = "res://assets/models/organics/stingray/stingray_rig_demo.tscn"


func _make() -> StingrayRigDemo:
	var d: StingrayRigDemo = (load(SCENE) as PackedScene).instantiate() as StingrayRigDemo
	runner.add_child(d)
	return d


func test_speed_keys() -> void:
	expect_near(StingrayRigDemo.speed_for_key(KEY_1), 0.0)
	expect_near(StingrayRigDemo.speed_for_key(KEY_2), 0.5)
	expect_near(StingrayRigDemo.speed_for_key(KEY_3), 1.0)
	expect(StingrayRigDemo.speed_for_key(KEY_4) < 0.0, "other keys are not speeds")


func test_handler_sets_speed() -> void:
	var d: StingrayRigDemo = _make()
	expect(d.handle_key(KEY_3), "3 handled")
	expect_near(d.glider.speed, 1.0)
	expect(d.handle_key(KEY_1), "1 handled")
	expect_near(d.glider.speed, 0.0)
	expect(d.handle_key(KEY_2), "2 handled")
	expect_near(d.glider.speed, 0.5)
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	d.free()


func test_loads_and_moves_bones() -> void:
	var d: StingrayRigDemo = _make()
	expect(d.glider.ready_ok, "every bone found")
	var skel: Skeleton3D = d.glider.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var i: int = skel.find_bone("wing_l3")
	d.glider.pose()
	var before: Quaternion = skel.get_bone_pose_rotation(i)
	d.glider.advance(0.5)
	d.glider.pose()
	expect(skel.get_bone_pose_rotation(i) != before, "bones moved")
	d.free()
