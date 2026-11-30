extends TestCase
## The octopus rig demo: loads with every bone found, moves the bones, keys 1/2/3 set the crawl amount, and the
## octopus crawls along its path, turns round and comes back.

const SCENE: String = "res://assets/models/organics/octopus/octopus_rig_demo.tscn"


func _make() -> OctopusRigDemo:
	var d: OctopusRigDemo = (load(SCENE) as PackedScene).instantiate() as OctopusRigDemo
	runner.add_child(d)
	return d


func test_crawl_keys() -> void:
	expect_near(OctopusRigDemo.crawl_for_key(KEY_1), 0.3)
	expect_near(OctopusRigDemo.crawl_for_key(KEY_2), 0.6)
	expect_near(OctopusRigDemo.crawl_for_key(KEY_3), 1.0)
	expect(OctopusRigDemo.crawl_for_key(KEY_4) < 0.0, "other keys are not crawl amounts")


func test_handler_sets_crawl() -> void:
	var d: OctopusRigDemo = _make()
	d.step(OctopusRigDemo.PAUSE_SECONDS + 0.1)   # idle over: now crawling
	expect(d.handle_key(KEY_3), "3 handled")
	expect_near(d.mover.crawl, 1.0)
	expect(d.handle_key(KEY_1), "1 handled")
	expect_near(d.mover.crawl, 0.3)
	expect(d.handle_key(KEY_2), "2 handled")
	expect_near(d.mover.crawl, 0.6)
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	d.free()


func test_injected_key_event() -> void:
	var d: OctopusRigDemo = _make()
	d.step(OctopusRigDemo.PAUSE_SECONDS + 0.1)
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = KEY_3
	ev.pressed = true
	d._unhandled_input(ev)
	expect_near(d.mover.crawl, 1.0, 0.0001, "injected 3")
	d.free()


func test_loads_and_moves_bones() -> void:
	var d: OctopusRigDemo = _make()
	expect(d.mover.ready_ok, "every bone found")
	var skel: Skeleton3D = d.octopus.get_node("Arm0").find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var i: int = skel.find_bone("arm_3")
	var before: Quaternion = skel.get_bone_pose_rotation(i)
	for _n: int in 20:
		d.mover.advance(0.5)
	d.mover.pose()
	expect(skel.get_bone_pose_rotation(i) != before, "arm bone moved")
	d.free()


func test_crawls_forward_then_back() -> void:
	var d: OctopusRigDemo = _make()
	var start: Vector3 = d.octopus.position
	d.step(OctopusRigDemo.PAUSE_SECONDS + 0.1)
	var guard: int = 0
	while d.octopus.rotation.y == 0.0 and guard < 20000:
		d.step(0.1)
		guard += 1
	expect_near(d.octopus.position.z - start.z, OctopusRigDemo.PATH_LENGTH, 0.001, "far end, forward of start")
	expect_near(d.mover.crawl, 0.0, 0.0001, "idle at the end")
	d.step(OctopusRigDemo.PAUSE_SECONDS + 0.1)
	guard = 0
	while d.octopus.rotation.y != 0.0 and guard < 20000:
		d.step(0.1)
		guard += 1
	expect_near(d.octopus.position.z, start.z, 0.001, "back home")
	d.free()
