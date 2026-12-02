extends TestCase
## The generated feather star: one rigged GLB, no script, a 25 cm crinoid, base on Y=0.

const SCENE: String = "res://assets/models/organics/feather_star/feather_star.tscn"


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func test_loads_with_no_script_and_one_mesh() -> void:
	var a: Node3D = _make()
	expect(a.get_script() == null, "the root carries no script")
	expect_eq(_meshes(a).size(), 1)
	a.queue_free()


func test_bounds_match_the_stated_size() -> void:
	var a: Node3D = _make()
	var m: MeshInstance3D = _meshes(a)[0]
	var b: AABB = a.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
	expect(b.size.x > 0.2 and b.size.x < 0.3, "about 25 cm across: %f" % b.size.x)
	expect(b.size.z > 0.2 and b.size.z < 0.3, "about 25 cm deep: %f" % b.size.z)
	expect(b.size.y > 0.15 and b.size.y < 0.34, "height: %f" % b.size.y)
	expect_near(b.position.y, 0.0, 0.01, "base on Y=0")
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.02, "centred on X")
	a.queue_free()


func test_surfaces_named_for_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	expect(names.has("feather_star_body"), "yellow role surface: %s" % [names])
	expect(names.has("feather_star_dark"), "black role surface: %s" % [names])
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


func _skel(root: Node3D) -> Skeleton3D:
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	expect_eq(found.size(), 1)
	return found[0] as Skeleton3D


func test_skeleton_has_the_named_bones() -> void:
	var a: Node3D = _make()
	var sk: Skeleton3D = _skel(a)
	expect_eq(sk.get_bone_count(), 31)
	expect(sk.find_bone("root") >= 0, "root bone")
	for k: int in 10:
		for i: int in 3:
			var b: int = sk.find_bone("a%d_%d" % [k, i])
			expect(b >= 0, "bone a%d_%d" % [k, i])
			expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "root" if i == 0 else "a%d_%d" % [k, i - 1])
	a.queue_free()


## Skinned position of every vertex whose nearest arm bone is in arm `k` (by rest position): the mean over those.
func _skinned_mean(mi: MeshInstance3D, sk: Skeleton3D, bone_prefix: String) -> Vector3:
	var skin: Skin = mi.skin
	var sum: Vector3 = Vector3.ZERO
	var n: int = 0
	for s: int in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for i: int in verts.size():
			var best: int = 0
			for j: int in 4:
				if weights[i * 4 + j] > weights[i * 4 + best]:
					best = j
			var bi: int = skin.get_bind_bone(bones[i * 4 + best])
			if bi < 0:
				bi = sk.find_bone(skin.get_bind_name(bones[i * 4 + best]))
			if not sk.get_bone_name(bi).begins_with(bone_prefix):
				continue
			var p: Vector3 = Vector3.ZERO
			for j: int in 4:
				var w: float = weights[i * 4 + j]
				if w > 0.0:
					var b: int = skin.get_bind_bone(bones[i * 4 + j])
					if b < 0:
						b = sk.find_bone(skin.get_bind_name(bones[i * 4 + j]))
					p += w * (sk.get_bone_global_pose(b) * skin.get_bind_pose(bones[i * 4 + j]) * verts[i])
			sum += p
			n += 1
	return sum / float(maxi(n, 1))


func test_moving_a_bone_moves_its_arm_only() -> void:
	var a: Node3D = _make()
	var sk: Skeleton3D = _skel(a)
	var mi: MeshInstance3D = _meshes(a)[0]
	var arm3_before: Vector3 = _skinned_mean(mi, sk, "a3_")
	var arm7_before: Vector3 = _skinned_mean(mi, sk, "a7_")
	sk.set_bone_pose_rotation(sk.find_bone("a3_1"), Quaternion(Vector3(0.0, 0.0, 1.0), -0.6))
	var arm3_after: Vector3 = _skinned_mean(mi, sk, "a3_")
	expect((arm3_after - arm3_before).length() > 0.003, "bending a3_1 moves arm 3: %s -> %s" % [arm3_before, arm3_after])
	expect((_skinned_mean(mi, sk, "a7_") - arm7_before).length() < 1e-5, "arm 7 stays put")
	a.queue_free()


const ROLES: Array[String] = ["feather_star_body", "feather_star_dark"]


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
