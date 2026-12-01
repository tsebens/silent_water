extends TestCase
## The clownfish rig demo: loads, moves the bones, and keys 1/2/3 map to speed.

const SCENE: String = "res://assets/models/organics/clownfish/clownfish_rig_demo.tscn"


func _make() -> ClownfishRigDemo:
	var d: ClownfishRigDemo = (load(SCENE) as PackedScene).instantiate() as ClownfishRigDemo
	runner.add_child(d)
	return d


func test_speed_keys() -> void:
	expect_near(ClownfishRigDemo.speed_for_key(KEY_1), 0.0)
	expect_near(ClownfishRigDemo.speed_for_key(KEY_2), 0.5)
	expect_near(ClownfishRigDemo.speed_for_key(KEY_3), 1.0)
	expect(ClownfishRigDemo.speed_for_key(KEY_4) < 0.0, "other keys are not speeds")


func test_handler_sets_speed() -> void:
	var d: ClownfishRigDemo = _make()
	expect(d.handle_key(KEY_3), "3 handled")
	expect_near(d.swimmer.modifier.speed, 1.0)
	expect(d.handle_key(KEY_1), "1 handled")
	expect_near(d.swimmer.modifier.speed, 0.0)
	expect(d.handle_key(KEY_2), "2 handled")
	expect_near(d.swimmer.modifier.speed, 0.5)
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	d.free()


func test_loads_and_moves_bones() -> void:
	var d: ClownfishRigDemo = _make()
	expect(d.swimmer.modifier.ready_ok, "every bone found")
	var skel: Skeleton3D = d.swimmer.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var i: int = skel.find_bone("spine3")
	d.swimmer.modifier.pose()
	var before: Quaternion = skel.get_bone_pose_rotation(i)
	d.swimmer.modifier.advance(0.5)
	d.swimmer.modifier.pose()
	expect(skel.get_bone_pose_rotation(i) != before, "bones moved")
	d.free()


## The pelvic fins are rigid on the spine bone holding their root, so over a full swim cycle they keep their rest
## placement against the body and cannot swing into it.
func test_pelvic_fins_do_not_clip_through_a_swim_cycle() -> void:
	var d: ClownfishRigDemo = _make()
	var skel: Skeleton3D = d.swimmer.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	d.swimmer.modifier.speed = 1.0
	var host: int = skel.find_bone("spine3")
	for tag: String in ["pelvic_l", "pelvic_r"]:
		var b: int = skel.find_bone(tag)
		expect(skel.get_bone_parent(b) == host, "%s hangs off spine3" % tag)
	d.swimmer.modifier.pose()
	var rest: Array[Transform3D] = []
	for tag: String in ["pelvic_l", "pelvic_r"]:
		rest.append(skel.get_bone_global_pose(host).affine_inverse() * skel.get_bone_global_pose(skel.find_bone(tag)))
	for _step: int in range(40):
		d.swimmer.modifier.advance(0.05)
		d.swimmer.modifier.pose()
		for k: int in range(2):
			var b: int = skel.find_bone(["pelvic_l", "pelvic_r"][k])
			var rel: Transform3D = skel.get_bone_global_pose(host).affine_inverse() * skel.get_bone_global_pose(b)
			expect(rel.origin.distance_to(rest[k].origin) < 0.001, "pelvic root stays put on the body")
			expect(rel.basis.get_rotation_quaternion().angle_to(rest[k].basis.get_rotation_quaternion()) < deg_to_rad(15.0),
					"pelvic fin stays within its flutter of rest")
	d.free()
