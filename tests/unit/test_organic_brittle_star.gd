extends TestCase
## The brittle star scene: a flat rigged creature about 20 cm across, on the floor, root and an 8-bone chain per arm.

const SCENE: String = "res://assets/models/organics/brittle_star/brittle_star.tscn"
const ARMS: int = 5
const ARM_BONES: int = 8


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


func _skeleton(s: Node3D) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_scene_loads_with_no_script() -> void:
	var s: Node3D = _make()
	expect(s != null, "scene loads")
	for n: Node in [s] + s.find_children("*", "", true, false):
		expect(n.get_script() == null, "no script on %s" % n.name)
	s.queue_free()


func test_about_20_cm_across_and_flat() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	var span: float = maxf(b.size.x, b.size.z)
	expect(span > 0.185 and span < 0.215, "about 20 cm across: %f" % span)
	expect(b.size.y < 0.012, "flat: %f" % b.size.y)
	expect_near(b.position.y, 0.0, 0.001, "lowest point on Y=0")
	expect(b.end.z > 0.08, "an arm toward +Z: %f" % b.end.z)
	s.queue_free()


func test_has_named_bones_and_a_skinned_mesh() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	expect(sk != null, "a Skeleton3D")
	expect(sk.get_bone_count() == 1 + ARMS * ARM_BONES, "root plus 8 bones per arm: %d" % sk.get_bone_count())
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


func test_bending_an_arm_lifts_its_tip_and_leaves_the_rest() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var names: Array[String] = ["root"]
	for k: int in range(ARMS):
		names.append("arm%d_%d" % [k, ARM_BONES - 1])
	var before: Dictionary = {}
	for n: String in names:
		before[n] = sk.get_bone_global_pose(sk.find_bone(n)).origin
	sk.set_bone_pose_rotation(sk.find_bone("arm0_1"), Quaternion(Vector3.RIGHT, deg_to_rad(-60.0)))
	var tip: Vector3 = sk.get_bone_global_pose(sk.find_bone("arm0_7")).origin
	expect(tip.y > (before["arm0_7"] as Vector3).y + 0.03, "arm 0's tip lifted: %f" % (tip.y - (before["arm0_7"] as Vector3).y))
	for n: String in names.slice(0, 1) + names.slice(2):
		var moved: float = (sk.get_bone_global_pose(sk.find_bone(n)).origin - (before[n] as Vector3)).length()
		expect_near(moved, 0.0, 0.0001, "%s stayed" % n)
	s.queue_free()


const ROLES: Array[String] = ["brittle_star_dark", "brittle_star_light"]


func _all_meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


## Every surface's role carries the spiny family (M28.20); every role is used.
func test_every_surface_role_is_spiny() -> void:
	var a: Node3D = _make()
	var used: Dictionary = {}
	for mi: MeshInstance3D in _all_meshes(a):
		for i: int in mi.mesh.get_surface_count():
			var mat: Material = mi.mesh.surface_get_material(i)
			var role: String = mat.resource_name if mat != null else ""
			used[role] = true
			expect(ROLES.has(role), "surface role %s is one of this asset's roles" % role)
	for r: String in ROLES:
		expect(used.has(r), "%s is used" % r)
		var m: WorldRoleMaterial = load("res://assets/palette/roles/%s.tres" % r) as WorldRoleMaterial
		expect(m != null and m.surface != null, "%s has a surface" % r)
		if m == null or m.surface == null:
			continue
		var sf: RoleSurface = m.surface
		expect(sf.detail != null and sf.detail.resource_path.contains("/spiny/"), "%s is the spiny family" % r)
		expect(sf.tiling > 0.0 and sf.tiling <= 1.0, "%s tiling in 0..1" % r)
		expect(sf.detail_strength >= 0.0 and sf.detail_strength <= 1.0, "%s detail strength in 0..1" % r)
		expect(sf.normal_strength >= 0.0 and sf.normal_strength <= 1.0, "%s normal strength in 0..1" % r)
		expect(sf.roughness_strength >= 0.0 and sf.roughness_strength <= 1.0, "%s roughness strength in 0..1" % r)
	a.queue_free()
