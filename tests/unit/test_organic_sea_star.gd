extends TestCase
## The sea star scene: a static faceted mesh, about 25 cm across, on the floor, one arm toward +Z.

const SCENE: String = "res://assets/models/organics/sea_star/sea_star.tscn"


func _box(n: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _make() -> Node3D:
	var s: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(s)
	return s


func test_scene_loads_with_no_script() -> void:
	var s: Node3D = _make()
	expect(s != null, "scene loads")
	expect(s.get_script() == null, "no script on the root")
	for n: Node in s.find_children("*", "", true, false):
		expect(n.get_script() == null, "no script on %s" % n.name)
	s.queue_free()


func test_about_25_cm_across() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.x > 0.23 and b.size.x < 0.27, "tip to tip about 25 cm: %f" % b.size.x)
	expect(b.size.y < 0.05, "low profile: %f" % b.size.y)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.005, "centred in X")
	s.queue_free()


func test_rests_on_the_floor() -> void:
	var s: Node3D = _make()
	expect_near(_box(s).position.y, 0.0, 0.001, "lowest point on Y=0")
	s.queue_free()


func test_one_arm_points_toward_plus_z() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.end.z > 0.12 and b.end.z < 0.14, "an arm tip on +Z: %f" % b.end.z)
	expect(b.position.z > -0.12 and b.position.z < -0.09, "the opposite side holds two arms, not one: %f" % b.position.z)
	s.queue_free()


const ARMS: int = 5
const ARM_BONES: int = 4
## The static sea star's bounds (m), before the rig: the rest pose must keep them.
const STATIC_SIZE: Vector3 = Vector3(0.2472, 0.0320, 0.2472)


func _skeleton(s: Node3D) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_has_named_bones_and_a_skinned_mesh() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	expect(sk != null, "a Skeleton3D")
	expect(sk.get_bone_count() == 1 + ARMS * ARM_BONES, "root plus 4 bones per arm: %d" % sk.get_bone_count())
	expect(sk.find_bone("root") >= 0, "bone root")
	for k: int in range(ARMS):
		for i: int in range(ARM_BONES):
			var b: int = sk.find_bone("arm%d_%d" % [k, i])
			expect(b >= 0, "bone arm%d_%d" % [k, i])
			var parent: int = sk.find_bone("root") if i == 0 else sk.find_bone("arm%d_%d" % [k, i - 1])
			expect(sk.get_bone_parent(b) == parent, "arm%d_%d parent" % [k, i])
	var skinned: int = 0
	for n: Node in s.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).skin != null:
			skinned += 1
	expect(skinned >= 1, "a skinned mesh")
	s.queue_free()


func test_rest_bounds_match_the_static_model() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect_near(b.size.x, STATIC_SIZE.x, 0.003, "width at rest")
	expect_near(b.size.y, STATIC_SIZE.y, 0.003, "height at rest")
	expect_near(b.size.z, STATIC_SIZE.z, 0.01, "depth at rest")
	s.queue_free()


func test_bending_an_arm_lifts_its_tip_and_leaves_the_rest() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var names: Array[String] = ["root"]
	for k: int in range(ARMS):
		names.append("arm%d_3" % k)
	var before: Dictionary = {}
	for n: String in names:
		before[n] = sk.get_bone_global_pose(sk.find_bone(n)).origin
	sk.set_bone_pose_rotation(sk.find_bone("arm0_0"), Quaternion(Vector3.RIGHT, deg_to_rad(-40.0)))
	var tip: Vector3 = sk.get_bone_global_pose(sk.find_bone("arm0_3")).origin
	expect(tip.y > (before["arm0_3"] as Vector3).y + 0.02, "arm 0's tip lifted: %f" % (tip.y - (before["arm0_3"] as Vector3).y))
	for n: String in names.slice(0, 1) + names.slice(2):
		var moved: float = (sk.get_bone_global_pose(sk.find_bone(n)).origin - (before[n] as Vector3)).length()
		expect_near(moved, 0.0, 0.0001, "%s stayed" % n)
	s.queue_free()
