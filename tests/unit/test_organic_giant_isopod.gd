extends TestCase
## The generated giant isopod: a rigged GLB, no script (a body root, a 3-bone chain per leg and antenna, an eye bone each), about 0.30 m long, on Y=0, head toward +Z, two palette roles.

const SCENE: String = "res://assets/models/organics/giant_isopod/giant_isopod.tscn"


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
	expect(b.size.z > 0.285 and b.size.z < 0.315, "about 0.30 m long: %f" % b.size.z)
	expect(b.size.x > 0.10 and b.size.x < 0.20, "a broad body: %f" % b.size.x)
	expect_near(b.position.y, 0.0, 5e-4, "feet on Y=0")
	expect_near(b.position.x + b.end.x, 0.0, 1e-3, "centred on X")
	expect_near(b.position.z + b.end.z, 0.0, 0.01, "centred on Z")
	a.queue_free()


func test_surfaces_named_for_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	expect_eq(mesh.get_surface_count(), 2)
	for role: String in ["giant_isopod_shell", "creature_isopod_eye"]:
		expect(names.has(role), "%s surface: %s" % [role, names])
	a.queue_free()


func _skel(root: Node3D) -> Skeleton3D:
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	expect_eq(found.size(), 1)
	return found[0] as Skeleton3D


func test_skeleton_has_the_named_bones() -> void:
	var a: Node3D = _make()
	var sk: Skeleton3D = _skel(a)
	expect_eq(sk.get_bone_count(), 1 + 2 * (7 * 3 + 3 + 1))
	expect(sk.find_bone("body") >= 0, "body bone")
	for side: String in ["R", "L"]:
		for k: int in 7:
			for i: int in 3:
				var b: int = sk.find_bone("leg%s%d_%d" % [side, k, i])
				expect(b >= 0, "leg bone %s%d_%d" % [side, k, i])
				expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "body" if i == 0 else "leg%s%d_%d" % [side, k, i - 1])
		for i: int in 3:
			expect(sk.find_bone("antenna%s_%d" % [side, i]) >= 0, "antenna bone %s_%d" % [side, i])
		expect(sk.find_bone("eye" + side) >= 0, "eye bone " + side)
	a.queue_free()


## Mean position of the skinned vertices within `radius` of `near` (rest pose), under the skeleton's current pose.
func _skinned_mean(mi: MeshInstance3D, sk: Skeleton3D, near: Vector3, radius: float) -> Vector3:
	var skin: Skin = mi.skin
	var sum: Vector3 = Vector3.ZERO
	var n: int = 0
	for s: int in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for i: int in verts.size():
			if verts[i].distance_to(near) > radius:
				continue
			var p: Vector3 = Vector3.ZERO
			for j: int in 4:
				var w: float = weights[i * 4 + j]
				if w > 0.0:
					var bi: int = bones[i * 4 + j]
					var b: int = skin.get_bind_bone(bi) if skin.get_bind_bone(bi) >= 0 else sk.find_bone(skin.get_bind_name(bi))
					p += w * (sk.get_bone_global_pose(b) * skin.get_bind_pose(bi) * verts[i])
			sum += p
			n += 1
	return sum / float(maxi(n, 1))


func _bone_moves_part(bone: String, axis: Vector3, near_bone: String) -> void:
	var a: Node3D = _make()
	var sk: Skeleton3D = _skel(a)
	var mi: MeshInstance3D = _meshes(a)[0]
	# the part sits at the tail of the bone's chain end: use the head of the named bone's child-most point
	var idx: int = sk.find_bone(near_bone)
	var near: Vector3 = sk.get_bone_global_rest(idx).origin
	var before: Vector3 = _skinned_mean(mi, sk, near, 0.004)
	sk.set_bone_pose_rotation(sk.find_bone(bone), Quaternion(axis, 0.6))
	var after: Vector3 = _skinned_mean(mi, sk, near, 0.004)
	expect(before.distance_to(after) > 0.002, "posing %s moves the part near %s: %s -> %s" % [bone, near_bone, before, after])
	a.queue_free()


func test_moving_a_leg_bone_moves_the_leg() -> void:
	_bone_moves_part("legR3_1", Vector3(1.0, 0.0, 0.0), "legR3_2")


func test_moving_an_antenna_bone_moves_the_antenna() -> void:
	_bone_moves_part("antennaR_0", Vector3(0.0, 0.0, 1.0), "antennaR_2")


## Every surface's role carries a family surface, except the documented eye roles (a small glossy eye is not a shell).
const EYE_ROLES: Array[String] = ["creature_isopod_eye"]


func test_every_role_has_a_family_surface() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	for i: int in mesh.get_surface_count():
		var mat: WorldRoleMaterial = mesh.surface_get_material(i) as WorldRoleMaterial
		expect(mat != null, "surface %d is a world role material" % i)
		if mat != null and not EYE_ROLES.has(mat.resource_name):
			expect(mat.surface != null, "%s has a family surface" % mat.resource_name)
	a.queue_free()
