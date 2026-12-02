extends TestCase
## The sea cucumber scene: a static soft body about 30 cm long, underside on Y=0, tentacle end toward +Z.

const SCENE: String = "res://assets/models/organics/sea_cucumber/sea_cucumber.tscn"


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


func test_about_30_cm_long() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.z > 0.275 and b.size.z < 0.325, "about 30 cm long: %f" % b.size.z)
	expect(b.size.x < b.size.z * 0.5, "narrower than it is long: %f" % b.size.x)
	expect(b.size.y < b.size.z * 0.35, "low profile: %f" % b.size.y)
	s.queue_free()


func test_base_is_on_the_floor() -> void:
	var s: Node3D = _make()
	expect_near(_box(s).position.y, 0.0, 0.001, "lowest point on Y=0")
	s.queue_free()


func test_centred_on_x_and_z() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.005, "centred in X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.025, "centred in Z")
	expect(b.end.z > 0.12, "the tentacle end reaches toward +Z: %f" % b.end.z)
	s.queue_free()


const SPINE_BONES: int = 6
## The static model's bounds (m) before the rig: the rest pose must keep them.
const STATIC_LENGTH: float = 0.285


func _skeleton(s: Node3D) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_has_named_spine_bones_and_a_skinned_mesh() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	expect(sk != null, "a Skeleton3D")
	expect(sk.get_bone_count() == SPINE_BONES, "six spine bones: %d" % sk.get_bone_count())
	for i: int in SPINE_BONES:
		var b: int = sk.find_bone("spine%d" % i)
		expect(b >= 0, "bone spine%d" % i)
		if i > 0:
			expect(sk.get_bone_parent(b) == sk.find_bone("spine%d" % (i - 1)), "spine%d parent" % i)
	var skinned: int = 0
	for n: Node in s.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).skin != null:
			skinned += 1
	expect(skinned >= 1, "a skinned mesh")
	s.queue_free()


func test_rest_pose_keeps_the_static_size_and_floor() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect_near(b.size.z, STATIC_LENGTH, 0.03, "length at rest")
	expect_near(b.position.y, 0.0, 0.001, "on the floor at rest")
	s.queue_free()


func test_moving_a_bone_moves_the_part_it_should() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var tail: Vector3 = sk.get_bone_global_pose(sk.find_bone("spine0")).origin
	var head: Vector3 = sk.get_bone_global_pose(sk.find_bone("spine5")).origin
	var mid: Vector3 = sk.get_bone_global_pose(sk.find_bone("spine2")).origin
	# Lifting spine3's head end (a turn about -X) raises spine5 and leaves the tail half alone.
	sk.set_bone_pose_rotation(sk.find_bone("spine3"), Quaternion(Vector3.LEFT, deg_to_rad(30.0)))
	var head2: Vector3 = sk.get_bone_global_pose(sk.find_bone("spine5")).origin
	expect(head2.y > head.y + 0.01, "the head end lifted: %f" % (head2.y - head.y))
	expect_near((sk.get_bone_global_pose(sk.find_bone("spine0")).origin - tail).length(), 0.0, 0.0001, "the tail stayed")
	expect_near((sk.get_bone_global_pose(sk.find_bone("spine2")).origin - mid).length(), 0.0, 0.0001, "spine2 stayed")
	s.queue_free()


const ROLES: Array[String] = ["cucumber_body", "cucumber_tentacle", "cucumber_mouth"]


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
