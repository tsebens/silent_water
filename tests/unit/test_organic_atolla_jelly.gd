extends TestCase
## The generated atolla jelly: one rigged GLB (root, 6 rim bones, 4 tentacle chains, a long-tentacle chain), no script, a 15 cm crimson bell on a darker crown band with a blue ring, about twenty tentacles and one long trailing one, centred on the origin.

const SCENE: String = "res://assets/models/organics/atolla_jelly/atolla_jelly.tscn"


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
	expect(b.size.x > 0.14 and b.size.x < 0.2, "about 15 cm across with its tentacles: %f" % b.size.x)
	expect(b.size.z > 0.14 and b.size.z < 0.2, "round: %f" % b.size.z)
	expect(b.size.y > 0.3 and b.size.y < 0.45, "bell and long tentacle: %f" % b.size.y)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.01, "centred on X")
	expect_near(b.position.y + b.size.y / 2.0, 0.0, 0.01, "centred on Y")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.01, "centred on Z")
	a.queue_free()


func test_surfaces_named_for_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	for role: String in ["atolla_bell", "atolla_band", "atolla_ring"]:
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


func _check_chain(sk: Skeleton3D, prefix: String, n: int) -> void:
	for i: int in n:
		var b: int = sk.find_bone("%s%d" % [prefix, i])
		expect(b >= 0, "bone %s%d" % [prefix, i])
		expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "root" if i == 0 else "%s%d" % [prefix, i - 1])


func test_skeleton_has_the_named_bones() -> void:
	var a: Node3D = _make()
	var sk: Skeleton3D = _skel(a)
	expect_eq(sk.get_bone_count(), 1 + 6 + 4 * 3 + 6)
	expect(sk.find_bone("root") >= 0, "root bone")
	for k: int in 6:
		var b: int = sk.find_bone("rim_%d" % k)
		expect(b >= 0, "bone rim_%d" % k)
		expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "root")
	for g: int in 4:
		_check_chain(sk, "tent%d_" % g, 3)
	_check_chain(sk, "long_", 6)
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
	var edge: Callable = func(v: Vector3) -> bool: return v.x > 0.05 and absf(v.z) < 0.02 and v.y > 0.1
	var before: Vector3 = _skinned_mean(mi, sk, edge)
	sk.set_bone_pose_rotation(sk.find_bone("rim_0"), Quaternion(Vector3(0.0, 0.0, 1.0), -0.5))
	var after: Vector3 = _skinned_mean(mi, sk, edge)
	expect(before.distance_to(after) > 0.003, "bending rim_0 moves the edge at +X: %s -> %s" % [before, after])
	a.queue_free()


func test_moving_the_long_chain_moves_the_long_tentacle() -> void:
	var a: Node3D = _make()
	var sk: Skeleton3D = _skel(a)
	var mi: MeshInstance3D = _meshes(a)[0]
	var low: Callable = func(v: Vector3) -> bool: return v.y < -0.12 and absf(v.x) < 0.04
	var before: Vector3 = _skinned_mean(mi, sk, low)
	sk.set_bone_pose_rotation(sk.find_bone("long_2"), Quaternion(Vector3(0.0, 0.0, 1.0), 0.5))
	var after: Vector3 = _skinned_mean(mi, sk, low)
	expect(before.distance_to(after) > 0.01, "bending long_2 moves the trailing tentacle: %s -> %s" % [before, after])
	a.queue_free()


func test_moving_a_tentacle_chain_moves_those_tentacles() -> void:
	var a: Node3D = _make()
	var sk: Skeleton3D = _skel(a)
	var mi: MeshInstance3D = _meshes(a)[0]
	var short: Callable = func(v: Vector3) -> bool: return v.x > 0.06 and absf(v.z) < 0.03 and v.y > 0.05 and v.y < 0.11
	var before: Vector3 = _skinned_mean(mi, sk, short)
	sk.set_bone_pose_rotation(sk.find_bone("tent0_1"), Quaternion(Vector3(0.0, 0.0, 1.0), 0.5))
	var after: Vector3 = _skinned_mean(mi, sk, short)
	expect(before.distance_to(after) > 0.003, "bending tent0_1 moves the short tentacles: %s -> %s" % [before, after])
	a.queue_free()


const FAMILY: Dictionary = {"atolla_bell": "gelatinous", "atolla_band": "gelatinous", "atolla_ring": "gelatinous"}
## Translucency, glow and double-sidedness the roles' predecessors had: [opacity, glow, double_sided] (M28.17).
const KEPT: Dictionary = {"atolla_bell": [1.0, &"", false], "atolla_band": [1.0, &"", false], "atolla_ring": [1.0, &"", false]}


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
