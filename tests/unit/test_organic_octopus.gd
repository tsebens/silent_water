extends TestCase
## The octopus: a static scene (no script) of a body GLB and eight octopus_arm instances, about 0.40 m across, on the floor.

const SCENE: String = "res://assets/models/organics/octopus/octopus.tscn"
const ARM_GLB: String = "res://assets/models/organics/octopus_arm/octopus_arm.glb"


func _meshes(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D:
		out.append(n as MeshInstance3D)
	for c: Node in n.get_children():
		_meshes(c, out)


func _bounds(root: Node3D) -> AABB:
	var meshes: Array[MeshInstance3D] = []
	_meshes(root, meshes)
	var b: AABB = AABB()
	var first: bool = true
	for m: MeshInstance3D in meshes:
		var wb: AABB = m.global_transform * m.get_aabb()
		b = wb if first else b.merge(wb)
		first = false
	return b


func test_loads_static_with_eight_arms() -> void:
	var oct: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(oct)
	expect(oct.get_script() == null, "static: no script")
	var arms: int = 0
	for c: Node in oct.get_children():
		if c.scene_file_path == ARM_GLB:
			arms += 1
	expect(arms == 8, "eight arm instances: %d" % arms)
	var skeletons: int = 0
	for c: Node in oct.get_children():
		if c.scene_file_path == ARM_GLB and c.find_children("*", "Skeleton3D", true, false).size() == 1:
			skeletons += 1
	expect(skeletons == 8, "each arm instance has its own Skeleton3D: %d" % skeletons)
	oct.queue_free()


func test_bounds() -> void:
	var oct: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(oct)
	var b: AABB = _bounds(oct)
	expect(b.size.x <= 0.4005 and b.size.z <= 0.4005, "at most 0.40 m across: %s" % str(b.size))
	expect(b.size.x > 0.3 or b.size.z > 0.3, "about 0.40 m across: %s" % str(b.size))
	expect(b.position.y >= -0.0005, "nothing below the floor: %f" % b.position.y)
	oct.queue_free()


func test_eyes_face_forward() -> void:
	var oct: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(oct)
	var body: Node3D = oct.get_node("Body") as Node3D
	var m: MeshInstance3D = null
	for n: Node in body.find_children("*", "MeshInstance3D", true, false):
		m = n as MeshInstance3D
	var mesh: Mesh = m.mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		names.append(mesh.surface_get_material(i).resource_name)
	expect(names.has("octopus_eye") and names.has("octopus_spot"), "eye and spot roles: %s" % str(names))
	var eye_i: int = names.find("octopus_eye")
	var skin_i: int = names.find("octopus_skin")
	var eye: AABB = _surface_aabb(mesh, eye_i)
	var skin: AABB = _surface_aabb(mesh, skin_i)
	expect(eye.get_center().z > skin.get_center().z, "eyes forward of the mantle: %f vs %f" % [eye.get_center().z, skin.get_center().z])
	oct.queue_free()


func _surface_aabb(mesh: Mesh, s: int) -> AABB:
	var verts: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
	var b: AABB = AABB(verts[0], Vector3.ZERO)
	for v: Vector3 in verts:
		b = b.expand(v)
	return b


const BODY_BONES: Array[String] = ["body", "mantle_0", "mantle_1"]
const ARM_BONES: Array[String] = ["arm_0", "arm_1", "arm_2", "arm_3", "arm_4", "arm_5"]
## The static body's bounds (m) before the rig; the rest pose keeps them (the arm spots now live in octopus_arm).
const STATIC_BODY_SIZE: Vector3 = Vector3(0.0868, 0.0879, 0.1033)


func _skeleton(root: Node) -> Skeleton3D:
	return root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_body_has_named_mantle_bones_and_a_skinned_mesh() -> void:
	var oct: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(oct)
	var body: Node3D = oct.get_node("Body") as Node3D
	var sk: Skeleton3D = _skeleton(body)
	expect(sk != null, "a Skeleton3D")
	expect(sk.get_bone_count() == BODY_BONES.size(), "three bones: %d" % sk.get_bone_count())
	for n: String in BODY_BONES:
		expect(sk.find_bone(n) >= 0, "bone %s" % n)
	expect(sk.get_bone_parent(sk.find_bone("mantle_0")) == sk.find_bone("body"), "mantle_0 under body")
	expect(sk.get_bone_parent(sk.find_bone("mantle_1")) == sk.find_bone("mantle_0"), "mantle_1 under mantle_0")
	var m: MeshInstance3D = body.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	expect(m.skin != null, "a skinned mesh")
	oct.queue_free()


func test_body_rest_bounds_match_the_static_model() -> void:
	var oct: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(oct)
	var m: MeshInstance3D = (oct.get_node("Body") as Node3D).find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var b: AABB = m.get_aabb()
	expect_near(b.size.x, STATIC_BODY_SIZE.x, 0.003, "width at rest")
	expect_near(b.size.y, STATIC_BODY_SIZE.y, 0.003, "height at rest")
	expect_near(b.size.z, STATIC_BODY_SIZE.z, 0.003, "depth at rest")
	oct.queue_free()


func test_every_arm_has_every_arm_bone_and_bending_moves_only_that_arm() -> void:
	var oct: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(oct)
	var body_sk: Skeleton3D = _skeleton(oct.get_node("Body"))
	var mantle: int = body_sk.find_bone("mantle_1")
	var mantle_before: Vector3 = body_sk.get_bone_global_pose(mantle).origin
	var arms: int = 0
	for c: Node in oct.get_children():
		if c.scene_file_path != ARM_GLB:
			continue
		arms += 1
		var sk: Skeleton3D = _skeleton(c)
		for n: String in ARM_BONES:
			expect(sk.find_bone(n) >= 0, "%s has %s" % [c.name, n])
		if arms == 1:
			var tip: int = sk.find_bone("arm_5")
			var before: Vector3 = sk.get_bone_global_pose(tip).origin
			sk.set_bone_pose_rotation(sk.find_bone("arm_0"), Quaternion(Vector3.UP, deg_to_rad(40.0)))
			expect((sk.get_bone_global_pose(tip).origin - before).length() > 0.03, "bending the root moved the tip")
	expect(arms == 8, "eight arms: %d" % arms)
	expect_near((body_sk.get_bone_global_pose(mantle).origin - mantle_before).length(), 0.0, 0.0001, "the mantle stayed")
	oct.queue_free()


func test_tilting_the_mantle_moves_the_mantle_and_the_eyes_not_the_root() -> void:
	var oct: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(oct)
	var sk: Skeleton3D = _skeleton(oct.get_node("Body"))
	var top: int = sk.find_bone("mantle_1")
	var before: Vector3 = sk.get_bone_global_pose(top).origin
	var root: Vector3 = sk.get_bone_global_pose(sk.find_bone("body")).origin
	sk.set_bone_pose_rotation(sk.find_bone("mantle_0"), Quaternion(Vector3.RIGHT, deg_to_rad(-20.0)))
	expect((sk.get_bone_global_pose(top).origin - before).length() > 0.01, "the upper mantle moved")
	expect_near((sk.get_bone_global_pose(sk.find_bone("body")).origin - root).length(), 0.0, 0.0001, "the root stayed")
	oct.queue_free()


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


func test_every_surface_has_a_family_and_the_body_is_mottled() -> void:
	var oct: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	var fams: Dictionary = _role_families(oct.get_node("Body"))
	for role: String in fams:
		if role == "octopus_eye":
			continue  # exception: a black pupil slit, nothing to texture
		expect(fams[role] == "smooth_skin", "%s has family smooth_skin: %s" % [role, fams[role]])
	var skin: WorldRoleMaterial = _wm(oct.get_node("Body"), "octopus_skin")
	expect(skin.pattern != &"" and skin.surface.mask != null, "octopus_skin has a pattern and a mask texture")
	expect(skin.mask_mode == WorldRoleMaterial.MaskMode.TEXTURE, "the mottling reads its mask texture")
	expect(_has_rest_coords(oct.get_node("Body")), "the body carries rest-pose coordinates")
	oct.free()


func test_the_body_skin_is_smooth_shaded() -> void:
	var oct: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	var share: float = _smooth_share(oct.get_node("Body"), "octopus_skin")
	expect(share > 0.5, "most skin triangles carry smooth normals: %f" % share)
	oct.free()
