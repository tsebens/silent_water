extends TestCase
## The generated sea pen: one rigged GLB, no script, a 40 cm sea pen, base on Y=0.

const SCENE: String = "res://assets/models/organics/sea_pen/sea_pen.tscn"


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
	expect(b.size.y > 0.38 and b.size.y < 0.44, "about 40 cm tall: %f" % b.size.y)
	expect(b.size.x > 0.15 and b.size.x < 0.34, "leaves spread sideways: %f" % b.size.x)
	expect(b.size.z < b.size.x, "flatter front to back than side to side")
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
	expect(names.has("sea_pen_body"), "body role surface: %s" % [names])
	expect(names.has("sea_pen_bulb"), "bulb role surface: %s" % [names])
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
	expect_eq(sk.get_bone_count(), 21)
	expect(sk.find_bone("root") >= 0, "root bone")
	for k: int in 5:
		for i: int in 4:
			var b: int = sk.find_bone("s%d_%d" % [k, i])
			expect(b >= 0, "bone s%d_%d" % [k, i])
			var parent: String = ("root" if i == 0 else "s%d_%d" % [k, i - 1])
			expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), parent)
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


func test_moving_a_bone_moves_its_part_only() -> void:
	var a: Node3D = _make()
	var sk: Skeleton3D = _skel(a)
	var mi: MeshInstance3D = _meshes(a)[0]
	var row1_before: Vector3 = _skinned_mean(mi, sk, "s1_")
	var row3_before: Vector3 = _skinned_mean(mi, sk, "s3_")
	var stalk_before: Vector3 = _skinned_mean(mi, sk, "s0_")
	sk.set_bone_pose_rotation(sk.find_bone("s1_1"), Quaternion(Vector3(0.0, 0.0, 1.0), -0.6))
	expect((_skinned_mean(mi, sk, "s1_") - row1_before).length() > 0.003, "bending s1_1 moves leaf row 1")
	expect((_skinned_mean(mi, sk, "s3_") - row3_before).length() < 1e-5, "row 3 stays put")
	expect((_skinned_mean(mi, sk, "s0_") - stalk_before).length() < 1e-5, "the stalk stays put")
	sk.set_bone_pose_rotation(sk.find_bone("s0_1"), Quaternion(Vector3(0.0, 0.0, 1.0), -0.6))
	expect((_skinned_mean(mi, sk, "s0_") - stalk_before).length() > 0.003, "bending s0_1 moves the stalk")
	a.queue_free()

const POROUS_ROLES: Array[String] = ["sea_pen_body", "sea_pen_bulb"]


## Every surface's role wears the porous family with a dapple pattern, on the asset's own role (M28.16).
func test_roles_use_the_porous_family() -> void:
	for r: String in POROUS_ROLES:
		var m: WorldRoleMaterial = load("res://assets/palette/roles/%s.tres" % r) as WorldRoleMaterial
		expect(m != null, "%s loads" % r)
		if m == null:
			continue
		expect(not ["fish_white", "organic_ochre", "organic_jelly_bell"].has(r), "%s is not a shared legacy role" % r)
		var s: RoleSurface = m.surface
		expect(s != null and s.detail != null and s.detail.resource_path.contains("/porous/"), "%s is the porous family" % r)
		expect(m.pattern != &"" and m.pattern_active(), "%s has an active dapple pattern" % r)
