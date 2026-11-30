extends TestCase
## The hermit crab rig demo: loads, moves the leg bones, keys 1/2/3 set speed, Space raises the claws, and the walk
## reverses at the end of its path.

const SCENE: String = "res://assets/models/organics/hermit_crab/hermit_crab_rig_demo.tscn"


func _make() -> HermitCrabRigDemo:
	var d: HermitCrabRigDemo = (load(SCENE) as PackedScene).instantiate() as HermitCrabRigDemo
	runner.add_child(d)
	return d


func test_speed_keys() -> void:
	expect_near(HermitCrabRigDemo.speed_for_key(KEY_1), 0.3)
	expect_near(HermitCrabRigDemo.speed_for_key(KEY_2), 0.6)
	expect_near(HermitCrabRigDemo.speed_for_key(KEY_3), 1.0)
	expect(HermitCrabRigDemo.speed_for_key(KEY_4) < 0.0, "other keys are not speeds")


func test_handler_sets_speed_and_raises() -> void:
	var d: HermitCrabRigDemo = _make()
	expect(d.handle_key(KEY_3), "3 handled")
	expect_near(d.walker.modifier.speed, 1.0)
	expect(d.handle_key(KEY_1), "1 handled")
	expect_near(d.walker.modifier.speed, 0.3)
	expect(d.handle_key(KEY_2), "2 handled")
	expect_near(d.walker.modifier.speed, 0.6)
	expect(not d.walker.modifier.is_raised(), "claws down")
	expect(d.handle_key(KEY_SPACE), "space handled")
	expect(d.walker.modifier.is_raised(), "claws raised")
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	d.free()


func test_loads_and_moves_leg_bones() -> void:
	var d: HermitCrabRigDemo = _make()
	expect(d.walker.modifier.ready_ok, "every bone found")
	var skel: Skeleton3D = d.walker.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var i: int = skel.find_bone("legR0_1")
	var before: Quaternion = skel.get_bone_pose_rotation(i)
	d.walker.modifier.advance(0.3)
	d.walker.modifier.pose()
	expect(skel.get_bone_pose_rotation(i) != before, "leg bone moved")
	d.free()


func test_walk_reverses_at_end_of_path() -> void:
	var d: HermitCrabRigDemo = _make()
	var x0: float = d.walker.position.x
	expect(d.walker.modifier.direction == CrabModifier.RIGHT, "starts toward +X")
	var guard: int = 0
	while d.walker.modifier.direction == CrabModifier.RIGHT and guard < 20000:
		d.step(0.05)
		guard += 1
	expect(d.walker.modifier.direction == CrabModifier.LEFT, "turned round")
	expect_near(d.walker.position.x - x0, HermitCrabRigDemo.PATH_LENGTH, 0.001, "at the far end")
	expect_near(d.walker.modifier.speed, 0.0, 0.0001, "stopped at the end")
	for _n: int in 40:
		d.step(0.05)
	expect(d.walker.modifier.speed > 0.0, "walking back")
	guard = 0
	while d.walker.modifier.direction == CrabModifier.LEFT and guard < 20000:
		d.step(0.05)
		guard += 1
	expect_near(d.walker.position.x, x0, 0.001, "back home")
	expect(d.walker.modifier.direction == CrabModifier.RIGHT, "loops")
	d.free()
