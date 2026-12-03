extends TestCase
## The octopus arm solid set: a GLB with a skin surface and a sucker surface, 0.17 to 0.19 m root to tip, on the floor.

const GLB: String = "res://assets/models/organics/octopus_arm/octopus_arm.glb"


func _meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func test_glb_loads_with_both_roles() -> void:
	var root: Node = (load(GLB) as PackedScene).instantiate()
	var meshes: Array[MeshInstance3D] = _meshes(root)
	expect(meshes.size() == 1, "one mesh")
	var mesh: Mesh = meshes[0].mesh
	expect(mesh.get_surface_count() == 3, "a surface per role: %d" % mesh.get_surface_count())
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		names.append(mesh.surface_get_material(i).resource_name)
	expect(names.has("octopus_skin"), "skin role: %s" % str(names))
	expect(names.has("octopus_sucker"), "sucker role: %s" % str(names))
	expect(names.has("octopus_spot"), "spot role (bends with the arm): %s" % str(names))
	root.free()


func test_fits_the_brief() -> void:
	var root: Node = (load(GLB) as PackedScene).instantiate()
	var m: MeshInstance3D = _meshes(root)[0]
	var b: AABB = m.get_aabb()
	expect(b.position.y >= -0.0005, "nothing below the floor: %f" % b.position.y)
	expect(b.size.x > 0.12 and b.size.x < 0.19, "runs along +X, within the arm's span: %f" % b.size.x)
	expect(b.position.x > -0.01, "root at the origin end: %f" % b.position.x)
	expect(b.end.y < 0.06, "lies along the seabed: %f" % b.end.y)
	expect(b.size.z < 0.12, "curl stays near the arm: %f" % b.size.z)
	root.free()


const BONES: Array[String] = ["arm_0", "arm_1", "arm_2", "arm_3", "arm_4", "arm_5"]
## The static arm's bounds (m), before the rig: the rest pose must keep them.
const STATIC_SIZE: Vector3 = Vector3(0.1826, 0.0395, 0.0637)


func _skeleton(root: Node) -> Skeleton3D:
	return root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_has_named_bones_and_a_skinned_mesh() -> void:
	var root: Node = (load(GLB) as PackedScene).instantiate()
	var sk: Skeleton3D = _skeleton(root)
	expect(sk != null, "a Skeleton3D")
	expect(sk.get_bone_count() == BONES.size(), "six bones: %d" % sk.get_bone_count())
	for i: int in range(BONES.size()):
		var b: int = sk.find_bone(BONES[i])
		expect(b >= 0, "bone %s" % BONES[i])
		expect(sk.get_bone_parent(b) == (-1 if i == 0 else sk.find_bone(BONES[i - 1])), "%s parent" % BONES[i])
	expect(_meshes(root)[0].skin != null, "a skinned mesh")
	root.free()


func test_rest_bounds_match_the_static_model() -> void:
	var root: Node = (load(GLB) as PackedScene).instantiate()
	var b: AABB = _meshes(root)[0].get_aabb()
	expect_near(b.size.x, STATIC_SIZE.x, 0.003, "length at rest")
	expect_near(b.size.y, STATIC_SIZE.y, 0.003, "height at rest")
	expect_near(b.size.z, STATIC_SIZE.z, 0.003, "depth at rest")
	root.free()


func test_bending_the_root_moves_the_tip() -> void:
	var root: Node = (load(GLB) as PackedScene).instantiate()
	runner.add_child(root)
	var sk: Skeleton3D = _skeleton(root)
	var tip: int = sk.find_bone("arm_5")
	var before: Vector3 = sk.get_bone_global_pose(tip).origin
	var mid: Vector3 = sk.get_bone_global_pose(sk.find_bone("arm_0")).origin
	sk.set_bone_pose_rotation(sk.find_bone("arm_0"), Quaternion(Vector3.UP, deg_to_rad(40.0)))
	expect((sk.get_bone_global_pose(tip).origin - before).length() > 0.03, "the tip moved")
	expect_near((sk.get_bone_global_pose(sk.find_bone("arm_0")).origin - mid).length(), 0.0, 0.0001, "the root stayed")
	root.queue_free()


## Surface family of a role (M28.13): the file name of the role material's RoleSurface, or "" for none.
func _family(mat: Material) -> String:
	var wm: WorldRoleMaterial = mat as WorldRoleMaterial
	if wm == null or wm.surface == null:
		return ""
	return wm.surface.resource_path.get_file().get_basename()


func _role_families(root: Node) -> Dictionary:
	var out: Dictionary = {}
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (n as MeshInstance3D).mesh
		for i: int in mesh.get_surface_count():
			var mat: Material = mesh.surface_get_material(i)
			out[mat.resource_name] = _family(mat)
	return out


func _wm(root: Node, role: String) -> WorldRoleMaterial:
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (n as MeshInstance3D).mesh
		for i: int in mesh.get_surface_count():
			if mesh.surface_get_material(i).resource_name == role:
				return mesh.surface_get_material(i) as WorldRoleMaterial
	return null


## Share of a role's triangles whose vertex normals differ from the face normal: 0 flat, near 1 smooth.
func _smooth_share(root: Node, role: String) -> float:
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (n as MeshInstance3D).mesh
		for s: int in mesh.get_surface_count():
			if mesh.surface_get_material(s).resource_name != role:
				continue
			var a: Array = mesh.surface_get_arrays(s)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var nr: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			var smooth: int = 0
			var tris: int = idx.size() / 3
			for t: int in tris:
				var i0: int = idx[t * 3]
				var i1: int = idx[t * 3 + 1]
				var i2: int = idx[t * 3 + 2]
				var fn: Vector3 = (v[i1] - v[i0]).cross(v[i2] - v[i0]).normalized()
				if nr[i0].dot(fn) < 0.999 or nr[i1].dot(fn) < 0.999 or nr[i2].dot(fn) < 0.999:
					smooth += 1
			return float(smooth) / maxf(float(tris), 1.0)
	return -1.0


## Every surface has rest-pose coordinates (UV = x, y and UV2 = z), so a mask does not slide with the pose.
func _has_rest_coords(root: Node) -> bool:
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (n as MeshInstance3D).mesh
		for i: int in mesh.get_surface_count():
			var a: Array = mesh.surface_get_arrays(i)
			if (a[Mesh.ARRAY_TEX_UV] as PackedVector2Array).is_empty() or (a[Mesh.ARRAY_TEX_UV2] as PackedVector2Array).is_empty():
				return false
	return true


func test_every_surface_has_a_family_and_the_arm_is_mottled() -> void:
	var root: Node = (load(GLB) as PackedScene).instantiate()
	var fams: Dictionary = _role_families(root)
	for role: String in fams:
		expect(fams[role] == "smooth_skin", "%s has family smooth_skin: %s" % [role, fams[role]])
	var skin: WorldRoleMaterial = _wm(root, "octopus_skin")
	expect(skin.pattern != &"" and skin.surface.mask != null, "octopus_skin has a pattern and a mask texture")
	expect(_has_rest_coords(root), "the arm carries rest-pose coordinates")
	root.free()


func test_the_arm_skin_is_smooth_shaded() -> void:
	var root: Node = (load(GLB) as PackedScene).instantiate()
	var share: float = _smooth_share(root, "octopus_skin")
	expect(share > 0.5, "most skin triangles carry smooth normals: %f" % share)
	root.free()
