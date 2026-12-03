extends TestCase
## The generated seaweed clump: one static GLB, no script, about 0.5 m tall, base on Y=0, leaning toward +X, three palette surfaces.

const SCENE: String = "res://assets/models/organics/seaweed/seaweed.tscn"


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func test_no_script_one_mesh() -> void:
	var a: Node3D = _make()
	expect(a.get_script() == null, "the root carries no script")
	expect_eq(_meshes(a).size(), 1)
	a.queue_free()


func test_bounding_box_and_lean() -> void:
	var a: Node3D = _make()
	var m: MeshInstance3D = _meshes(a)[0]
	var xf: Transform3D = a.global_transform.affine_inverse() * m.global_transform
	var b: AABB = xf * m.get_aabb()
	expect_near(b.position.y, 0.0, 1e-4, "base on Y=0")
	expect(b.end.y > 0.475 and b.end.y < 0.525, "about 50 cm tall: %f" % b.end.y)
	expect(b.position.x < 0.0 and b.end.x > 0.0 and b.position.z < 0.0 and b.end.z > 0.0, "bounds enclose the holdfast: %s" % b)
	# the upper half's mean vertex X is positive: the clump leans toward +X
	var sum: float = 0.0
	var n: int = 0
	for i: int in m.mesh.get_surface_count():
		for v: Vector3 in m.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
			var p: Vector3 = xf * v
			if p.y > b.end.y / 2.0:
				sum += p.x
				n += 1
	expect(n > 0 and sum / float(n) > 0.0, "upper half leans toward +X")
	a.queue_free()


func test_three_surfaces_named_for_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	expect_eq(mesh.get_surface_count(), 3)
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	for role: String in FIBROUS_ROLES:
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


const PLANTS: int = 6
const PLANT_BONES: int = 4
## The static clump's bounds (m), before the rig: the rest pose must keep them.
const STATIC_HEIGHT: float = 0.4966


func _skeleton(s: Node3D) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_has_named_bones_and_a_skinned_mesh() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	expect(sk != null, "a Skeleton3D")
	expect(sk.get_bone_count() == 1 + PLANTS * PLANT_BONES, "root plus 4 bones per stipe: %d" % sk.get_bone_count())
	expect(sk.find_bone("root") >= 0, "bone root")
	for k: int in range(PLANTS):
		for i: int in range(PLANT_BONES):
			var b: int = sk.find_bone("s%d_%d" % [k, i])
			expect(b >= 0, "bone s%d_%d" % [k, i])
			var parent: int = sk.find_bone("root") if i == 0 else sk.find_bone("s%d_%d" % [k, i - 1])
			expect(sk.get_bone_parent(b) == parent, "s%d_%d parent" % [k, i])
	var skinned: int = 0
	for m: MeshInstance3D in _meshes(s):
		if m.skin != null:
			skinned += 1
	expect(skinned >= 1, "a skinned mesh")
	s.queue_free()


func test_rest_bounds_match_the_static_model() -> void:
	var s: Node3D = _make()
	var m: MeshInstance3D = _meshes(s)[0]
	var b: AABB = s.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
	expect_near(b.end.y, STATIC_HEIGHT, 0.003, "height at rest")
	expect_near(b.position.y, 0.0, 0.001, "base on Y=0")
	s.queue_free()


func test_fronds_are_weighted_to_their_stipe_chain() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var mesh: Mesh = _meshes(s)[0].mesh
	var frond: int = -1
	for i: int in mesh.get_surface_count():
		if mesh.surface_get_material(i).resource_name == "seaweed_clump_frond":
			frond = i
	expect(frond >= 0, "a frond surface")
	var arrays: Array = mesh.surface_get_arrays(frond)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] as PackedInt32Array
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array
	var tip_bound: int = 0
	for v: int in verts.size():
		if verts[v].y > 0.45:
			for j: int in range(4):
				if weights[v * 4 + j] > 0.5:
					var bn: String = sk.get_bone_name(bones[v * 4 + j])
					expect(bn.begins_with("s") and bn.ends_with("_3"), "a frond tip follows its chain's last bone: %s" % bn)
					tip_bound += 1
	expect(tip_bound > 0, "frond tips found")
	s.queue_free()


func test_bending_a_stipe_moves_its_tip_and_leaves_the_holdfast() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var names: Array[String] = ["root"]
	for k: int in range(PLANTS):
		names.append("s%d_3" % k)
	var before: Dictionary = {}
	for n: String in names:
		before[n] = sk.get_bone_global_pose(sk.find_bone(n)).origin
	sk.set_bone_pose_rotation(sk.find_bone("s0_0"), Quaternion(Vector3.BACK, deg_to_rad(40.0)))
	var tip: Vector3 = sk.get_bone_global_pose(sk.find_bone("s0_3")).origin
	expect((tip - (before["s0_3"] as Vector3)).length() > 0.03, "stipe 0's tip moved: %s" % (tip - (before["s0_3"] as Vector3)))
	for n: String in names.slice(0, 1) + names.slice(2):
		var moved: float = (sk.get_bone_global_pose(sk.find_bone(n)).origin - (before[n] as Vector3)).length()
		expect_near(moved, 0.0, 0.0001, "%s stayed" % n)
	s.queue_free()

const FIBROUS_ROLES: Array[String] = ["seaweed_clump_stipe", "seaweed_clump_frond", "seaweed_clump_bladder"]

## Every surface's role wears the fibrous family, fibres running up the plant (M28.19).
func _expect_fibrous(roles: Array[String]) -> void:
	for r: String in roles:
		var m: WorldRoleMaterial = load("res://assets/palette/roles/%s.tres" % r) as WorldRoleMaterial
		expect(m != null, "%s loads" % r)
		if m == null:
			continue
		var s: RoleSurface = m.surface
		expect(s != null, "%s has a surface" % r)
		if s == null:
			continue
		expect(s.detail != null and s.detail.resource_path.contains("/fibrous/"), "%s is the fibrous family" % r)
		expect(s.orientation == RoleSurface.Direction.POS_Y, "%s fibres run up (+Y)" % r)
		expect(s.tiling > 0.0 and s.tiling <= 1.0, "%s tiling in 0..1: %f" % [r, s.tiling])


func test_roles_use_the_fibrous_family() -> void:
	_expect_fibrous(FIBROUS_ROLES)


## Smooth-shaded (M28.19): where several vertices share a position, their normals agree up to sign (a thickened sheet
## has a back face). Flat shading gives each face its own normal at a shared corner, so about two thirds of the shared
## positions disagreed; smoothing leaves only the hard strap rims (crease angle), a third at most.
func test_mesh_is_smooth_shaded() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var shared: int = 0
	var disagree: int = 0
	var stipe_shared: int = 0
	var stipe_disagree: int = 0
	for i: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(i)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array
		var first: Dictionary = {}
		for v: int in verts.size():
			var key: Vector3i = Vector3i((verts[v] * 1e4).round())
			if not first.has(key):
				first[key] = v
				continue
			var bad: bool = absf(normals[first[key] as int].dot(normals[v])) < 0.9
			shared += 1
			disagree += int(bad)
			if mesh.surface_get_material(i).resource_name == "seaweed_clump_stipe":
				stipe_shared += 1
				stipe_disagree += int(bad)
	expect(shared > 0 and stipe_shared > 0, "vertices share positions")
	expect(disagree < shared * 0.45, "smooth-shaded: %d of %d shared corners disagree" % [disagree, shared])
	expect(stipe_disagree < stipe_shared * 0.3, "the hexagonal stipes are smooth: %d of %d" % [stipe_disagree, stipe_shared])
	a.queue_free()
