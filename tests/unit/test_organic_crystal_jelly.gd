extends TestCase
## The generated crystal jelly: one rigged GLB (root, 8 rim bones, 4 arm chains, 8 tentacle chains), no script, a 20 cm dome bell over long fine tentacles, centred on the origin.

const SCENE: String = "res://assets/models/organics/crystal_jelly/crystal_jelly.tscn"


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
	expect(b.size.x > 0.19 and b.size.x < 0.215, "bell about 20 cm across: %f" % b.size.x)
	expect(b.size.z > 0.19 and b.size.z < 0.215, "round: %f" % b.size.z)
	expect(b.size.y > 0.28 and b.size.y < 0.42, "bell and long tentacles: %f" % b.size.y)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.01, "centred on X")
	expect_near(b.position.y + b.size.y / 2.0, 0.0, 0.01, "centred on Y")
	a.queue_free()


func test_surfaces_named_for_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	for role: String in ["crystal_bell", "crystal_fine", "light_crystal"]:
		expect(names.has(role), "%s surface: %s" % [role, names])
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
	expect_eq(sk.get_bone_count(), 1 + 8 + 4 * 3 + 8 * 4)
	expect(sk.find_bone("root") >= 0, "root bone")
	for k: int in 8:
		var b: int = sk.find_bone("rim_%d" % k)
		expect(b >= 0, "bone rim_%d" % k)
		expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "root")
	for q: int in 4:
		for i: int in 3:
			var b: int = sk.find_bone("arm%d_%d" % [q, i])
			expect(b >= 0, "bone arm%d_%d" % [q, i])
			expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "root" if i == 0 else "arm%d_%d" % [q, i - 1])
	for g: int in 8:
		for i: int in 4:
			var b: int = sk.find_bone("tent%d_%d" % [g, i])
			expect(b >= 0, "bone tent%d_%d" % [g, i])
			expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "root" if i == 0 else "tent%d_%d" % [g, i - 1])
	a.queue_free()


## Mean position of the skinned vertices that satisfy `pick` (given the rest vertex), under the skeleton's current pose.
func _skinned_mean(mi: MeshInstance3D, sk: Skeleton3D, pick: Callable) -> Vector3:
	var skin: Skin = mi.skin
	var sum: Vector3 = Vector3.ZERO
	var n: int = 0
	for s: int in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for i: int in verts.size():
			if not (pick.call(verts[i]) as bool):
				continue
			var p: Vector3 = Vector3.ZERO
			for j: int in 4:
				var w: float = weights[i * 4 + j]
				if w > 0.0:
					var idx: int = bones[i * 4 + j]
					var b: int = skin.get_bind_bone(idx) if skin.get_bind_bone(idx) >= 0 else sk.find_bone(skin.get_bind_name(idx))
					p += w * (sk.get_bone_global_pose(b) * skin.get_bind_pose(idx) * verts[i])
			sum += p
			n += 1
	expect(n > 0, "some vertices picked")
	return sum / float(maxi(n, 1))


func test_moving_a_rim_bone_moves_the_bell_edge() -> void:
	var a: Node3D = _make()
	var sk: Skeleton3D = _skel(a)
	var mi: MeshInstance3D = _meshes(a)[0]
	var edge: Callable = func(v: Vector3) -> bool: return v.x > 0.08 and absf(v.z) < 0.02 and v.y > -0.05
	var before: Vector3 = _skinned_mean(mi, sk, edge)
	sk.set_bone_pose_rotation(sk.find_bone("rim_0"), Quaternion(Vector3(0.0, 0.0, 1.0), -0.5))
	var after: Vector3 = _skinned_mean(mi, sk, edge)
	expect(before.distance_to(after) > 0.005, "bending rim_0 moves the edge at +X: %s -> %s" % [before, after])
	a.queue_free()


func test_moving_a_tentacle_bone_moves_the_tentacles() -> void:
	var a: Node3D = _make()
	var sk: Skeleton3D = _skel(a)
	var mi: MeshInstance3D = _meshes(a)[0]
	var low: Callable = func(v: Vector3) -> bool: return v.y < -0.15 and v.x > 0.03 and absf(v.z) < 0.04
	var before: Vector3 = _skinned_mean(mi, sk, low)
	sk.set_bone_pose_rotation(sk.find_bone("tent0_1"), Quaternion(Vector3(0.0, 0.0, 1.0), 0.4))
	var after: Vector3 = _skinned_mean(mi, sk, low)
	expect(before.distance_to(after) > 0.005, "bending tent0_1 moves the tentacles: %s -> %s" % [before, after])
	a.queue_free()


const FAMILY: Dictionary = {"crystal_bell": "gelatinous", "crystal_fine": "gelatinous", "light_crystal": "spotted_glow"}
## Translucency, glow and double-sidedness the roles' predecessors had: [opacity, glow, double_sided] (M28.17).
const KEPT: Dictionary = {"crystal_bell": [0.12, &"", false], "crystal_fine": [1.0, &"", false], "light_crystal": [1.0, &"light_ok", false]}


func test_every_role_has_its_family_surface() -> void:
	var a: Node3D = _make()
	var used: Dictionary = {}
	for n: Node in a.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		for i: int in mi.mesh.get_surface_count():
			var m: WorldRoleMaterial = mi.mesh.surface_get_material(i) as WorldRoleMaterial
			if m != null:
				used[m.resource_name] = m
	for role: String in FAMILY:
		expect(used.has(role), "the scene uses %s" % role)
	for role: String in used:
		expect(FAMILY.has(role), "%s has a family" % role)
		if not FAMILY.has(role):
			continue
		var m: WorldRoleMaterial = used[role]
		var f: RoleSurface = load("res://assets/palette/textures/%s/%s.tres" % [FAMILY[role], FAMILY[role]]) as RoleSurface
		expect(m.surface != null and m.surface.detail == f.detail and m.surface.mask == f.mask, "%s takes the %s surface" % [role, FAMILY[role]])
		var k: Array = KEPT[role]
		expect_near(m.opacity, k[0], 0.0001, "%s opacity kept" % role)
		expect(m.glow == k[1], "%s glow kept" % role)
		expect(m.double_sided == k[2], "%s double-sided kept" % role)
	a.queue_free()
