extends TestCase
## The brittle star rig demo: loads, moves the bones, keys 1/2/3 set the crawl, and the star turns at the end of its creep.

const SCENE: String = "res://assets/models/organics/brittle_star/brittle_star_rig_demo.tscn"


func _make() -> BrittleStarRigDemo:
	var d: BrittleStarRigDemo = (load(SCENE) as PackedScene).instantiate() as BrittleStarRigDemo
	runner.add_child(d)
	return d


func _key(code: Key) -> InputEventKey:
	var e: InputEventKey = InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e


func test_crawl_keys() -> void:
	expect_near(BrittleStarRigDemo.crawl_for_key(KEY_1), 0.0)
	expect_near(BrittleStarRigDemo.crawl_for_key(KEY_2), 0.5)
	expect_near(BrittleStarRigDemo.crawl_for_key(KEY_3), 1.0)
	expect(BrittleStarRigDemo.crawl_for_key(KEY_4) < 0.0, "other keys are not crawls")


func test_injected_keys_set_crawl() -> void:
	var d: BrittleStarRigDemo = _make()
	d._unhandled_input(_key(KEY_3))
	expect_near(d.crawler.crawl, 1.0)
	d._unhandled_input(_key(KEY_2))
	expect_near(d.crawler.crawl, 0.5)
	d._unhandled_input(_key(KEY_1))
	expect_near(d.crawler.crawl, 0.0)
	d._unhandled_input(_key(KEY_Z))
	expect_near(d.crawler.crawl, 0.0)
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	d.free()


func test_loads_and_moves_bones() -> void:
	var d: BrittleStarRigDemo = _make()
	expect(d.crawler.ready_ok, "every bone found")
	expect_near(d.crawler.crawl, 0.0)
	var skel: Skeleton3D = d.crawler.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var i: int = skel.find_bone("arm0_3")
	var before: Quaternion = skel.get_bone_pose_rotation(i)
	d.crawler.advance(0.5)
	d.crawler.pose()
	expect(skel.get_bone_pose_rotation(i) != before, "bones moved")
	d.free()


func test_turns_back_after_creeping() -> void:
	var d: BrittleStarRigDemo = _make()
	d.handle_key(KEY_3)
	var start: Vector3 = d.crawler.position
	d.crawler.position += d.crawler.transform.basis.orthonormalized() * d.crawler.heading() * (BrittleStarRigDemo.CREEP_DISTANCE + 0.001)
	d._turn_if_due()
	var out_heading: Vector3 = d.crawler.transform.basis.orthonormalized() * d.crawler.heading()
	expect(out_heading.dot(d._outward) < -0.99, "now heading back")
	d.crawler.position = start
	d._turn_if_due()
	expect((d.crawler.transform.basis.orthonormalized() * d.crawler.heading()).dot(d._outward) > 0.99, "outbound again")
	d.free()
