extends TestCase
## The generated seagrass patch: a rigged GLB (a root bone and 18 three-bone chains, no script), 40 cm tall, about 60 cm across, base on Y=0, palette roles only, within the 8,000 triangle budget.

const PATH: String = "res://assets/models/organics/seagrass/seagrass.tscn"


func _make() -> Node3D:
	var n: Node3D = (load(PATH) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func test_bounds_match_the_height_and_base_on_floor() -> void:
	var a: Node3D = _make()
	expect(a.get_script() == null, "no script")
	var ms: Array[MeshInstance3D] = _meshes(a)
	expect_eq(ms.size(), 1)
	var b: AABB = a.global_transform.affine_inverse() * ms[0].global_transform * ms[0].get_aabb()
	expect_near(b.position.y, 0.0, 1e-3, "base on Y=0")
	expect_near(b.end.y, 0.4, 0.01, "about 40 cm tall, about 60 cm across")
	expect(b.position.x < 0.0 and b.end.x > 0.0 and b.position.z < 0.0 and b.end.z > 0.0, "bounds enclose the origin: %s" % b)
	expect(maxf(b.size.x, b.size.z) > 0.54 and maxf(b.size.x, b.size.z) < 0.66, "about 60 cm across: %s" % b)
	a.queue_free()


func test_surfaces_are_palette_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		names.append(mesh.surface_get_material(i).resource_name)
	for role: String in ["seaweed_frond", "seagrass_sand"]:
		expect(names.has(role), "%s surface: %s" % [role, names])
	for n: String in names:
		expect(["seaweed_frond", "kelp_olive", "seagrass_sand"].has(n), "known role: %s" % n)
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
	expect_eq(sk.get_bone_count(), 55)
	expect(sk.find_bone("root") >= 0, "root bone")
	for k: int in 18:
		for i: int in 3:
			var b: int = sk.find_bone("s%d_%d" % [k, i])
			expect(b >= 0, "bone s%d_%d" % [k, i])
			expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "root" if i == 0 else "s%d_%d" % [k, i - 1])
	a.queue_free()


## Mean X of the skinned vertices above 10 cm under the skeleton's current pose.
func _skinned_top_x(mi: MeshInstance3D, sk: Skeleton3D) -> float:
	var skin: Skin = mi.skin
	var sum: float = 0.0
	var n: int = 0
	for s: int in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for i: int in verts.size():
			if verts[i].y < 0.1:
				continue
			var p: Vector3 = Vector3.ZERO
			for j: int in 4:
				var w: float = weights[i * 4 + j]
				if w > 0.0:
					var b: int = skin.get_bind_bone(bones[i * 4 + j]) if skin.get_bind_bone(bones[i * 4 + j]) >= 0 else sk.find_bone(skin.get_bind_name(bones[i * 4 + j]))
					p += w * (sk.get_bone_global_pose(b) * skin.get_bind_pose(bones[i * 4 + j]) * verts[i])
			sum += p.x
			n += 1
	return sum / float(maxi(n, 1))


func test_moving_a_bone_moves_its_part() -> void:
	var a: Node3D = _make()
	var sk: Skeleton3D = _skel(a)
	var mi: MeshInstance3D = _meshes(a)[0]
	var before: float = _skinned_top_x(mi, sk)
	for k: int in 18:
		sk.set_bone_pose_rotation(sk.find_bone("s%d_1" % k), Quaternion(Vector3(0.0, 0.0, 1.0), -0.5))
	var after: float = _skinned_top_x(mi, sk)
	expect(absf(after - before) > 0.02, "bending the chains moves the blades: %f -> %f" % [before, after])
	a.queue_free()
