extends TestCase
## The generated crab: one static GLB, no script, about 0.2 m across the legs, standing on Y=0, three palette roles.

const SCENE: String = "res://assets/models/organics/crab/crab.tscn"


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func test_root_is_node3d_without_script() -> void:
	var a: Node3D = _make()
	expect(a.get_script() == null, "the root carries no script")
	expect(not _meshes(a).is_empty(), "a mesh exists")
	a.queue_free()


func test_bounds_and_floor() -> void:
	var a: Node3D = _make()
	var m: MeshInstance3D = _meshes(a)[0]
	var b: AABB = (a.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
	expect(b.size.x > 0.18 and b.size.x < 0.22, "about 0.20 m across the legs: %f" % b.size.x)
	expect_near(b.position.y, 0.0, 5e-4, "standing on Y=0")
	expect_near(b.position.x + b.end.x, 0.0, 1e-3, "centred on X")
	expect(b.end.z > 0.1, "claws reach toward +Z: %f" % b.end.z)
	a.queue_free()


func test_surfaces_named_for_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	expect_eq(mesh.get_surface_count(), 3)
	for role: String in ["crab_carapace", "crab_leg", "crab_claw"]:
		expect(names.has(role), "%s surface: %s" % [role, names])
	a.queue_free()


const LEG_BONES: int = 4
## The static crab's bounds (m), before the rig: the rest pose must keep them.
const STATIC_SIZE: Vector3 = Vector3(0.2002, 0.0715, 0.2017)


func _skeleton(s: Node3D) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _tip(sk: Skeleton3D, bone: String) -> Vector3:
	return sk.get_bone_global_pose(sk.find_bone(bone)).origin


func test_has_named_bones_and_a_skinned_mesh() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	expect(sk != null, "a Skeleton3D")
	expect(sk.get_bone_count() == 43, "43 bones: %d" % sk.get_bone_count())
	expect(sk.find_bone("carapace") >= 0, "bone carapace")
	for side: String in ["R", "L"]:
		for k: int in range(4):
			for i: int in range(LEG_BONES):
				var b: int = sk.find_bone("leg%s%d_%d" % [side, k, i])
				expect(b >= 0, "bone leg%s%d_%d" % [side, k, i])
				var parent: int = sk.find_bone("carapace") if i == 0 else sk.find_bone("leg%s%d_%d" % [side, k, i - 1])
				expect(sk.get_bone_parent(b) == parent, "leg%s%d_%d parent" % [side, k, i])
		for n: String in ["claw%s_arm0", "claw%s_arm1", "claw%s_palm", "claw%s_finger", "eye%s"]:
			expect(sk.find_bone(n % side) >= 0, "bone %s" % (n % side))
	var skinned: int = 0
	for m: MeshInstance3D in _meshes(s):
		if m.skin != null:
			skinned += 1
	expect(skinned >= 1, "a skinned mesh")
	s.queue_free()


func test_rest_bounds_match_the_static_model() -> void:
	var s: Node3D = _make()
	var m: MeshInstance3D = _meshes(s)[0]
	var b: AABB = (s.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
	expect_near(b.size.x, STATIC_SIZE.x, 0.003, "width at rest")
	expect_near(b.size.y, STATIC_SIZE.y, 0.003, "height at rest")
	expect_near(b.size.z, STATIC_SIZE.z, 0.003, "depth at rest")
	s.queue_free()


func test_rotating_a_leg_root_moves_its_tip_and_leaves_the_carapace() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var carapace: Vector3 = _tip(sk, "carapace")
	var before: Vector3 = _tip(sk, "legR0_3")
	var other: Vector3 = _tip(sk, "legL0_3")
	sk.set_bone_pose_rotation(sk.find_bone("legR0_0"), Quaternion(Vector3.FORWARD, deg_to_rad(35.0)))
	expect((_tip(sk, "legR0_3") - before).length() > 0.02, "the leg's tip moved")
	expect_near((_tip(sk, "carapace") - carapace).length(), 0.0, 0.0001, "carapace stayed")
	expect_near((_tip(sk, "legL0_3") - other).length(), 0.0, 0.0001, "the opposite leg stayed")
	s.queue_free()


func test_rotating_the_moving_finger_opens_the_claw() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var palm: Vector3 = _tip(sk, "clawR_palm")
	var tip_before: Vector3 = sk.get_bone_global_pose(sk.find_bone("clawR_finger")) * Vector3(0, 0, 0.04)
	sk.set_bone_pose_rotation(sk.find_bone("clawR_finger"), Quaternion(Vector3.UP, deg_to_rad(35.0)))
	var tip_after: Vector3 = sk.get_bone_global_pose(sk.find_bone("clawR_finger")) * Vector3(0, 0, 0.04)
	expect((tip_after - tip_before).length() > 0.01, "the moving finger swung: %f" % (tip_after - tip_before).length())
	expect_near((_tip(sk, "clawR_palm") - palm).length(), 0.0, 0.0001, "palm stayed")
	s.queue_free()


## Every surface's role carries a family surface. The crab has no eye role: its eye stalks are bone.
func test_every_role_has_a_family_surface() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	for i: int in mesh.get_surface_count():
		var mat: WorldRoleMaterial = mesh.surface_get_material(i) as WorldRoleMaterial
		expect(mat != null and mat.surface != null, "surface %d has a family surface" % i)
	a.queue_free()


## Mean number of distinct normals per distinct position on a surface: 1 is fully smooth, 3 or more is faceted.
func _normals_per_position(mesh: Mesh, role: String) -> float:
	for i: int in mesh.get_surface_count():
		if mesh.surface_get_material(i).resource_name != role:
			continue
		var arrays: Array = mesh.surface_get_arrays(i)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var seen: Dictionary = {}
		for k: int in verts.size():
			var key: Vector3i = Vector3i((verts[k] * 1e5).round())
			var nk: Vector3i = Vector3i((norms[k] * 100.0).round())
			if not seen.has(key):
				seen[key] = {}
			(seen[key] as Dictionary)[nk] = true
		var total: int = 0
		for key: Vector3i in seen:
			total += (seen[key] as Dictionary).size()
		return float(total) / float(seen.size())
	return -1.0


func test_carapace_is_smooth_and_legs_are_crisp() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var carapace: float = _normals_per_position(mesh, "crab_carapace")
	var legs: float = _normals_per_position(mesh, "crab_leg")
	expect(carapace > 0.0 and carapace < 2.0 and carapace < legs - 1.0, "carapace normals per position %f" % carapace)
	expect(legs >= 3.0, "legs stay crisp: %f normals per position" % legs)
	a.queue_free()


func test_triangle_count_unchanged() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var tris: int = 0
	for i: int in mesh.get_surface_count():
		tris += (mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	expect_eq(tris, 1696)
	a.queue_free()
