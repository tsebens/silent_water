extends TestCase
## The generated sea fan: one rigged GLB (a root bone and a 4-bone chain per primary branch), no script, a flat fan about 80 cm tall standing in the XY plane, base on Y=0.

const SCENE: String = "res://assets/models/organics/sea_fan/sea_fan.tscn"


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
	expect(b.size.y > 0.74 and b.size.y < 0.86, "about 80 cm tall: %f" % b.size.y)
	expect(b.size.x > 0.5 and b.size.x < 1.0, "a fan 0.5 to 1 m wide: %f" % b.size.x)
	expect(b.size.z < 0.09, "flat, in the XY plane: %f" % b.size.z)
	expect_near(b.position.y, 0.0, 0.01, "base on Y=0")
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.08, "centred on X")
	a.queue_free()


func test_surfaces_named_for_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	expect(names.has("sea_fan_body"), "fan role surface: %s" % [names])
	expect(names.has("sea_fan_stem"), "stem role surface: %s" % [names])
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
			expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "root" if i == 0 else "s%d_%d" % [k, i - 1])
	a.queue_free()


## Mean X of the skinned vertices above 30 cm under the skeleton's current pose.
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
			if verts[i].y < 0.3:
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
	sk.set_bone_pose_rotation(sk.find_bone("s2_1"), Quaternion(Vector3(0.0, 0.0, 1.0), -0.5))
	var after: float = _skinned_top_x(mi, sk)
	expect(absf(after - before) > 0.005, "bending s2_1 moves the fan: %f -> %f" % [before, after])
	a.queue_free()

const POROUS_ROLES: Array[String] = ["sea_fan_body", "sea_fan_stem"]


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
