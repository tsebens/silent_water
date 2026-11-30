extends TestCase
## The anglerfish rig demo: loads, moves the bones, and its keys map 1/2/3 to speed and Space to the snap.

const SCENE: String = "res://assets/models/organics/anglerfish/anglerfish_rig_demo.tscn"


func _make() -> AnglerfishRigDemo:
	var d: AnglerfishRigDemo = (load(SCENE) as PackedScene).instantiate() as AnglerfishRigDemo
	runner.add_child(d)
	return d


func test_speed_keys() -> void:
	expect_near(AnglerfishRigDemo.speed_for_key(KEY_1), 0.0)
	expect_near(AnglerfishRigDemo.speed_for_key(KEY_2), 0.5)
	expect_near(AnglerfishRigDemo.speed_for_key(KEY_3), 1.0)
	expect(AnglerfishRigDemo.speed_for_key(KEY_4) < 0.0, "other keys are not speeds")


func test_handler_sets_speed_and_snaps() -> void:
	var d: AnglerfishRigDemo = _make()
	expect(d.handle_key(KEY_3), "3 handled")
	expect_near(d.swimmer.speed, 1.0)
	expect(d.handle_key(KEY_1), "1 handled")
	expect_near(d.swimmer.speed, 0.0)
	expect(d.handle_key(KEY_2), "2 handled")
	expect_near(d.swimmer.speed, 0.5)
	expect(not d.swimmer.is_snapping(), "not snapping yet")
	expect(d.handle_key(KEY_SPACE), "space handled")
	expect(d.swimmer.is_snapping(), "snapping")
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	d.free()


func test_loads_and_moves_bones() -> void:
	var d: AnglerfishRigDemo = _make()
	expect(d.swimmer.ready_ok, "every bone found")
	expect(d.swimmer.position.y > 0.0, "hovers above the grid")
	var skel: Skeleton3D = d.swimmer.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var i: int = skel.find_bone("spine1")
	var before: Quaternion = skel.get_bone_pose_rotation(i)
	d.swimmer.advance(0.5)
	d.swimmer.pose()
	expect(skel.get_bone_pose_rotation(i) != before, "bones moved")
	d.free()
