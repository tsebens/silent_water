extends TestCase
## The sea turtle rig demo: loads, moves the bones, and keys 1/2/3 map to three distinct speeds.

const SCENE: String = "res://assets/models/organics/sea_turtle/sea_turtle_rig_demo.tscn"


func _make() -> SeaTurtleRigDemo:
	var d: SeaTurtleRigDemo = (load(SCENE) as PackedScene).instantiate() as SeaTurtleRigDemo
	runner.add_child(d)
	return d


func test_speed_keys() -> void:
	expect_near(SeaTurtleRigDemo.speed_for_key(KEY_1), 0.0)
	expect_near(SeaTurtleRigDemo.speed_for_key(KEY_2), 0.5)
	expect_near(SeaTurtleRigDemo.speed_for_key(KEY_3), 1.0)
	expect(SeaTurtleRigDemo.speed_for_key(KEY_4) < 0.0, "other keys are not speeds")


func test_handler_sets_speed() -> void:
	var d: SeaTurtleRigDemo = _make()
	expect(d.handle_key(KEY_3), "3 handled")
	expect_near(d.swimmer.modifier.speed, 1.0)
	expect(d.handle_key(KEY_1), "1 handled")
	expect_near(d.swimmer.modifier.speed, 0.0)
	expect(d.handle_key(KEY_2), "2 handled")
	expect_near(d.swimmer.modifier.speed, 0.5)
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	d.free()


func test_loads_and_moves_bones() -> void:
	var d: SeaTurtleRigDemo = _make()
	expect(d.swimmer.modifier != null and d.swimmer.modifier.ready_ok, "every bone found")
	var skel: Skeleton3D = d.swimmer.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var i: int = skel.find_bone("front_l1")
	d.swimmer.modifier.pose()
	var before: Quaternion = skel.get_bone_pose_rotation(i)
	d.swimmer.modifier.advance(0.5)
	d.swimmer.modifier.pose()
	expect(skel.get_bone_pose_rotation(i) != before, "bones moved")
	d.free()
