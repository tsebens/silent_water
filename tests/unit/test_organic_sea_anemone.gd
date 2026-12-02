extends TestCase
## The generated sea anemone: one static GLB, no script, 15 cm tall and across, base on Y=0, two palette surfaces.

const SCENE: String = "res://assets/models/organics/sea_anemone/sea_anemone.tscn"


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


func test_bounding_box() -> void:
	var a: Node3D = _make()
	var m: MeshInstance3D = _meshes(a)[0]
	var b: AABB = a.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
	expect_near(b.position.y, 0.0, 1e-4, "base on Y=0")
	expect(b.end.y > 0.1425 and b.end.y < 0.1575, "about 15 cm tall: %f" % b.end.y)
	expect(b.size.x > 0.135 and b.size.x < 0.165 and b.size.z > 0.135 and b.size.z < 0.165, "about 15 cm across: %s" % b.size)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.003, "centred on X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.003, "centred on Z")
	a.queue_free()


func test_two_surfaces_named_for_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	expect_eq(mesh.get_surface_count(), 2)
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	expect(names.has("sea_anemone_column"), "column role surface: %s" % [names])
	expect(names.has("sea_anemone_tentacle"), "tentacle role surface: %s" % [names])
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


const SECTORS: Array[int] = [2, 3, 4, 5, 6]
## The static anemone's bounds (m), before the rig: the rest pose must keep them.
const STATIC_SIZE: Vector3 = Vector3(0.1541, 0.1500, 0.1529)


func _skeleton(s: Node3D) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _skinned_mesh(s: Node3D) -> MeshInstance3D:
	for n: Node in s.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).skin != null:
			return n as MeshInstance3D
	return null


## Skeleton-space position of every vertex of every surface, skinned with the skeleton's current pose, plus each
## vertex's bone names and weights.
func _skin(s: Node3D) -> Array[Dictionary]:
	var sk: Skeleton3D = _skeleton(s)
	var mi: MeshInstance3D = _skinned_mesh(s)
	var out: Array[Dictionary] = []
	for si: int in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(si)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] as PackedInt32Array
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array
		for v: int in verts.size():
			var pos: Vector3 = Vector3.ZERO
			var names: Dictionary = {}
			for k: int in range(4):
				var w: float = weights[v * 4 + k]
				if w <= 0.0:
					continue
				var bi: int = mi.skin.get_bind_bone(bones[v * 4 + k]) if mi.skin.get_bind_bone(bones[v * 4 + k]) >= 0 \
						else sk.find_bone(mi.skin.get_bind_name(bones[v * 4 + k]))
				pos += w * (sk.get_bone_global_pose(bi) * mi.skin.get_bind_pose(bones[v * 4 + k]) * verts[v])
				names[sk.get_bone_name(bi)] = w
			out.append({"pos": pos, "rest": verts[v], "bones": names})
	return out


func test_has_named_bones_and_a_skinned_mesh() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var total: int = 2
	for n: int in SECTORS:
		total += n
	expect_eq(sk.get_bone_count(), total)
	expect(sk.find_bone("col_0") >= 0 and sk.find_bone("col_1") >= 0, "column bones")
	expect_eq(sk.get_bone_parent(sk.find_bone("col_1")), sk.find_bone("col_0"))
	for r: int in range(SECTORS.size()):
		for k: int in range(SECTORS[r]):
			var b: int = sk.find_bone("s%d_%d" % [r + 1, k])
			expect(b >= 0, "bone s%d_%d" % [r + 1, k])
			expect_eq(sk.get_bone_parent(b), sk.find_bone("col_1"))
	expect(_skinned_mesh(s) != null, "a skinned mesh")
	s.queue_free()


func test_rest_bounds_match_the_static_model() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect_near(b.size.x, STATIC_SIZE.x, 0.003, "width at rest")
	expect_near(b.size.y, STATIC_SIZE.y, 0.003, "height at rest")
	expect_near(b.size.z, STATIC_SIZE.z, 0.003, "depth at rest")
	s.queue_free()


func _box(s: Node3D) -> AABB:
	var m: MeshInstance3D = _skinned_mesh(s)
	return s.global_transform.affine_inverse() * m.global_transform * m.get_aabb()


func test_rotating_a_sector_bone_moves_its_tentacles_and_not_the_base() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skeleton(s)
	var rest: Array[Dictionary] = _skin(s)
	sk.set_bone_pose_rotation(sk.find_bone("s5_0"), Quaternion(Vector3.RIGHT, deg_to_rad(50.0)))
	var posed: Array[Dictionary] = _skin(s)
	var moved: int = 0
	var base_moved: int = 0
	var other_moved: int = 0
	for i: int in rest.size():
		var d: float = ((posed[i]["pos"] as Vector3) - (rest[i]["pos"] as Vector3)).length()
		var names: Dictionary = rest[i]["bones"] as Dictionary
		if names.has("s5_0"):
			if d > 0.002:
				moved += 1
		elif (rest[i]["rest"] as Vector3).y < 0.008:
			if d > 0.0001:
				base_moved += 1
		elif d > 0.0001:
			other_moved += 1
	expect(moved > 100, "vertices of sector s5_0's tentacles moved: %d" % moved)
	expect_eq(base_moved, 0)
	expect_eq(other_moved, 0)
	s.queue_free()


func test_boundary_tentacles_blend_both_sectors() -> void:
	var s: Node3D = _make()
	var even: int = 0
	var uneven: int = 0
	for v: Dictionary in _skin(s):
		var names: Dictionary = v["bones"] as Dictionary
		if names.has("s1_0") and names.has("s1_1"):
			if absf((names["s1_0"] as float) - 0.5) < 0.01:
				even += 1
			else:
				uneven += 1
	expect(even > 0, "ring 1 tentacles on a sector boundary take both bones evenly")
	expect(uneven > 0, "ring 1 tentacles off the boundary lean toward their own sector")
	s.queue_free()


const ROLES: Array[String] = ["sea_anemone_column", "sea_anemone_tentacle"]


## Every surface's role carries the gelatinous family (M28.18).
func test_every_surface_role_is_gelatinous() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _skinned_mesh(a).mesh
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		var role: String = mat.resource_name if mat != null else ""
		expect(ROLES.has(role), "surface %d role %s is a sea anemone role" % [i, role])
	for r: String in ROLES:
		var m: WorldRoleMaterial = load("res://assets/palette/roles/%s.tres" % r) as WorldRoleMaterial
		expect(m != null and m.surface != null, "%s has a surface" % r)
		if m == null or m.surface == null:
			continue
		var s: RoleSurface = m.surface
		expect(s.detail != null and s.detail.resource_path.contains("/gelatinous/"), "%s is the gelatinous family" % r)
		expect(s.tiling > 0.0 and s.tiling <= 1.0, "%s tiling in 0..1" % r)
		expect(s.detail_strength >= 0.0 and s.detail_strength <= 1.0, "%s detail strength in 0..1" % r)
		expect(s.normal_strength >= 0.0 and s.normal_strength <= 1.0, "%s normal strength in 0..1" % r)
		expect(s.roughness_strength >= 0.0 and s.roughness_strength <= 1.0, "%s roughness strength in 0..1" % r)
	a.queue_free()


## Smooth-shaded: the built mesh shares normals between facets, so it has far fewer distinct normals per
## triangle than a flat model (which has exactly one per triangle).
func test_mesh_is_smooth_shaded() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _skinned_mesh(a).mesh
	var tris: int = 0
	var smooth_corners: int = 0
	var corners: int = 0
	for si: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(si)
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
		tris += idx.size() / 3
		for t: int in idx.size() / 3:
			var n0: Vector3 = normals[idx[t * 3]]
			var n1: Vector3 = normals[idx[t * 3 + 1]]
			var n2: Vector3 = normals[idx[t * 3 + 2]]
			corners += 1
			if n0.dot(n1) < 0.9999 or n0.dot(n2) < 0.9999:
				smooth_corners += 1
	expect_eq(tris, 2716)
	expect(smooth_corners > corners / 2, "most triangles carry varying normals: %d of %d" % [smooth_corners, corners])
	a.queue_free()
