extends TestCase
## The sea cucumber rig demo: loads headless, keys set the intensity, the bones move, it turns back after creeping.

const SCENE: String = "res://assets/models/organics/sea_cucumber/sea_cucumber_rig_demo.tscn"


func _make() -> SeaCucumberRigDemo:
	var d: SeaCucumberRigDemo = (load(SCENE) as PackedScene).instantiate() as SeaCucumberRigDemo
	runner.add_child(d)
	return d


func _key(code: Key) -> InputEventKey:
	var e: InputEventKey = InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e


func test_intensity_keys() -> void:
	expect(SeaCucumberRigDemo.intensity_for_key(KEY_1) < SeaCucumberRigDemo.intensity_for_key(KEY_2), "1 below 2")
	expect(SeaCucumberRigDemo.intensity_for_key(KEY_2) < SeaCucumberRigDemo.intensity_for_key(KEY_3), "2 below 3")
	expect_near(SeaCucumberRigDemo.intensity_for_key(KEY_3), 1.0)
	expect(SeaCucumberRigDemo.intensity_for_key(KEY_4) < 0.0, "other keys are not intensities")


func test_injected_keys_set_intensity() -> void:
	var d: SeaCucumberRigDemo = _make()
	d._unhandled_input(_key(KEY_3))
	expect_near(d.creeper.intensity, 1.0)
	d._unhandled_input(_key(KEY_1))
	expect_near(d.creeper.intensity, SeaCucumberRigDemo.intensity_for_key(KEY_1))
	d._unhandled_input(_key(KEY_Z))
	expect_near(d.creeper.intensity, SeaCucumberRigDemo.intensity_for_key(KEY_1))
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	d.free()


func test_loads_and_moves_bones() -> void:
	var d: SeaCucumberRigDemo = _make()
	expect(d.creeper.ready_ok, "every bone found")
	var skel: Skeleton3D = d.creeper.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var i: int = skel.find_bone("spine3")
	d.creeper.set_phase(0.0)
	d.creeper.pose()
	var before: Quaternion = skel.get_bone_pose_rotation(i)
	d.creeper.advance(2.0)
	d.creeper.pose()
	expect(skel.get_bone_pose_rotation(i) != before, "bones moved")
	d.free()


func test_turns_back_after_creeping() -> void:
	var d: SeaCucumberRigDemo = _make()
	var start: Vector3 = d.creeper.position
	d.creeper.position += d.creeper.transform.basis.orthonormalized() * d.creeper.heading() * (SeaCucumberRigDemo.CREEP_DISTANCE + 0.001)
	d._turn_if_due()
	expect((d.creeper.transform.basis.orthonormalized() * d.creeper.heading()).dot(d._outward) < -0.99, "now heading back")
	d.creeper.position = start
	d._turn_if_due()
	expect((d.creeper.transform.basis.orthonormalized() * d.creeper.heading()).dot(d._outward) > 0.99, "outbound again")
	d.free()
