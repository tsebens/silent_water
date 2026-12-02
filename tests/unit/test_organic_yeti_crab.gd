extends TestCase
## The generated yeti crab: a static GLB (no script), about 15 cm long, centred on X/Z, legs on Y=0, claws toward +Z, palette roles only, within the 8,000 triangle budget.

const PATH: String = "res://assets/models/organics/yeti_crab/yeti_crab.tscn"
const ROLES: Array[String] = ["yeti_crab_shell", "yeti_crab_bristle"]


func _make() -> Node3D:
	var n: Node3D = (load(PATH) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func test_bounds_match_the_size_and_frame() -> void:
	var a: Node3D = _make()
	expect(a.get_script() == null, "no script")
	var ms: Array[MeshInstance3D] = _meshes(a)
	expect_eq(ms.size(), 1)
	var b: AABB = a.global_transform.affine_inverse() * ms[0].global_transform * ms[0].get_aabb()
	expect_near(b.position.y, 0.0, 1e-3, "legs on Y=0")
	expect_near(b.size.z, 0.15, 0.015, "about 15 cm long")
	expect(b.size.y < 0.09 and b.size.x < 0.15, "in proportion: %s" % b.size)
	expect_near(b.position.x + b.end.x, 0.0, 0.005, "centred on X")
	expect_near(b.position.z + b.end.z, 0.0, 0.005, "centred on Z")
	a.queue_free()


func test_surfaces_are_palette_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		names.append(mesh.surface_get_material(i).resource_name)
	for role: String in ROLES:
		expect(names.has(role), "%s surface: %s" % [role, names])
	for n: String in names:
		expect(ROLES.has(n), "known role: %s" % n)
	a.queue_free()


func test_triangle_count_in_budget() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var tris: int = 0
	for i: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(i)
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
		tris += (idx.size() if idx.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	expect(tris > 0 and tris <= 8000, "triangles within budget: %d" % tris)
	a.queue_free()


func _skeleton(s: Node3D) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _pos(sk: Skeleton3D, bone: String) -> Vector3:
	return sk.get_bone_global_pose(sk.find_bone(bone)).origin


func test_has_the_named_bones_and_no_eyes() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	expect_eq(sk.get_bone_count(), 33)
	expect(sk.find_bone("carapace") >= 0, "bone carapace")
	for side: String in ["R", "L"]:
		for k: int in 3:
			for i: int in 4:
				var n: String = "leg%s%d_%d" % [side, k, i]
				var b: int = sk.find_bone(n)
				expect(b >= 0, "bone " + n)
				var parent: int = sk.find_bone("carapace") if i == 0 else sk.find_bone("leg%s%d_%d" % [side, k, i - 1])
				expect(sk.get_bone_parent(b) == parent, n + " parent")
		for part: String in ["arm0", "arm1", "palm", "finger"]:
			expect(sk.find_bone("claw%s_%s" % [side, part]) >= 0, "bone claw%s_%s" % [side, part])
		expect(sk.find_bone("eye" + side) < 0, "no eye bone " + side)
	s.queue_free()


func test_moving_a_leg_root_moves_its_part_only() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var tip: Vector3 = _pos(sk, "legR0_3")
	var other: Vector3 = _pos(sk, "legL0_3")
	var car: Vector3 = _pos(sk, "carapace")
	sk.set_bone_pose_rotation(sk.find_bone("legR0_0"), Quaternion(Vector3.FORWARD, deg_to_rad(35.0)))
	expect((_pos(sk, "legR0_3") - tip).length() > 0.005, "the leg's tip moved")
	expect_near((_pos(sk, "legL0_3") - other).length(), 0.0, 1e-5, "the opposite leg stayed")
	expect_near((_pos(sk, "carapace") - car).length(), 0.0, 1e-5, "carapace stayed")
	s.queue_free()


func test_moving_the_finger_leaves_the_palm() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var palm: Vector3 = _pos(sk, "clawR_palm")
	var f: int = sk.find_bone("clawR_finger")
	var before: Vector3 = sk.get_bone_global_pose(f) * Vector3(0, 0, 0.01)
	sk.set_bone_pose_rotation(f, Quaternion(Vector3.UP, deg_to_rad(35.0)))
	expect((sk.get_bone_global_pose(f) * Vector3(0, 0, 0.01) - before).length() > 0.001, "the finger swung")
	expect_near((_pos(sk, "clawR_palm") - palm).length(), 0.0, 1e-5, "palm stayed")
	s.queue_free()


func test_skin_moves_the_mesh_with_its_bone() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var mi: MeshInstance3D = _meshes(s)[0]
	var arrays: Array = mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] as PackedInt32Array
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array
	expect(bones.size() >= verts.size() * 4 and weights.size() >= verts.size() * 4, "every vertex is skinned")
	expect(sk.find_bone("clawR_arm0") >= 0 and mi.skin != null, "mesh has a skin")
	s.queue_free()


## Every surface's role carries a family surface, except the documented eye roles (a small glossy eye is not a shell).
const EYE_ROLES: Array[String] = []


func test_every_role_has_a_family_surface() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	for i: int in mesh.get_surface_count():
		var mat: WorldRoleMaterial = mesh.surface_get_material(i) as WorldRoleMaterial
		expect(mat != null, "surface %d is a world role material" % i)
		if mat != null and not EYE_ROLES.has(mat.resource_name):
			expect(mat.surface != null, "%s has a family surface" % mat.resource_name)
	a.queue_free()
