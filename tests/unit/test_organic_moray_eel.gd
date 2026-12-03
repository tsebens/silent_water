extends TestCase
## The moray eel scene: a rigged smooth-shaded moray eel, no script, about 1.2 m long, nose toward +Z.

const SCENE: String = "res://assets/models/organics/moray_eel/moray_eel.tscn"
const BONES: Array[String] = ["spine0", "spine1", "spine2", "spine3", "spine4", "spine5", "spine6", "spine7", "tail", "jaw"]


func _body_box(root: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var b: AABB = root.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func test_scene_loads_with_no_script() -> void:
	var ps: PackedScene = load(SCENE) as PackedScene
	expect(ps != null, "moray eel scene loads")
	var f: Node3D = ps.instantiate() as Node3D
	runner.add_child(f)
	expect(f.get_script() == null, "root has no script")
	f.queue_free()


func test_length_and_centring() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var b: AABB = _body_box(f)
	expect(b.size.z > 1.08 and b.size.z < 1.32, "about 1.2 m long: %f" % b.size.z)
	expect(b.size.y < 0.36, "a slim body: %f" % b.size.y)
	expect(b.size.x < 0.3, "a slim body: %f" % b.size.x)
	expect_near(b.get_center().x, 0.0, 0.02, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.02, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.02, "centred in Z")
	f.queue_free()


func _skeleton(f: Node3D) -> Skeleton3D:
	return f.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


## Every skinned vertex in skeleton space with the skeleton's current pose, as the GPU would skin it.
func _skinned_points(f: Node3D, sk: Skeleton3D) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		if m.skin == null:
			continue
		var bone_of: Array[int] = []
		for i: int in range(m.skin.get_bind_count()):
			var bi: int = m.skin.get_bind_bone(i)
			bone_of.append(bi if bi >= 0 else sk.find_bone(m.skin.get_bind_name(i)))
		var to_skel: Transform3D = sk.global_transform.affine_inverse() * m.global_transform
		for s: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			for v: int in range(verts.size()):
				var p: Vector3 = Vector3.ZERO
				for k: int in range(4):
					var w: float = weights[v * 4 + k]
					if w > 0.0:
						var j: int = joints[v * 4 + k]
						p += w * (sk.get_bone_global_pose(bone_of[j]) * m.skin.get_bind_pose(j) * verts[v])
				out.append(to_skel * p)
	return out


## Largest distance any vertex in `region` (a test on its rest position) moved between two poses of the same vertices.
func _max_move(rest: PackedVector3Array, posed: PackedVector3Array, region: Callable) -> float:
	var most: float = 0.0
	for i: int in range(rest.size()):
		if bool(region.call(rest[i])):
			most = maxf(most, rest[i].distance_to(posed[i]))
	return most


func test_has_named_bones() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	expect(sk != null, "a Skeleton3D")
	for b: String in BONES:
		expect(sk.find_bone(b) >= 0, "bone %s" % b)
	expect(sk.get_bone_parent(sk.find_bone("tail")) == sk.find_bone("spine7"), "the tail is the last spine child")
	expect(sk.get_bone_parent(sk.find_bone("spine1")) == sk.find_bone("spine0"), "the spine is a chain")
	expect(sk.get_bone_parent(sk.find_bone("jaw")) == sk.find_bone("spine0"), "the jaw hinges on the head")
	f.queue_free()


func test_spine_tail_and_jaw_bones_move_their_parts() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var rest: PackedVector3Array = _skinned_points(f, sk)
	expect(rest.size() > 100, "skinned vertices read back")
	var head: Callable = func(p: Vector3) -> bool: return p.z > 0.5
	var tail_tip: Callable = func(p: Vector3) -> bool: return p.z < -0.5
	var rear: Callable = func(p: Vector3) -> bool: return p.z < 0.0
	# a mid-body spine bone bends the tail but leaves the head
	sk.set_bone_pose_rotation(sk.find_bone("spine4"), Quaternion(Vector3.UP, deg_to_rad(25.0)))
	var posed: PackedVector3Array = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_tip) > 0.05, "the tail followed the spine: %f" % _max_move(rest, posed, tail_tip))
	expect_near(_max_move(rest, posed, head), 0.0, 0.0005, "the head stayed")
	# the tail bone swings the tail tip and leaves the head
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("tail"), Quaternion(Vector3.UP, deg_to_rad(30.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_tip) > 0.02, "the tail tip moved: %f" % _max_move(rest, posed, tail_tip))
	expect_near(_max_move(rest, posed, head), 0.0, 0.0005, "the head stayed")
	# the jaw opens the front only
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("jaw"), Quaternion(Vector3.RIGHT, deg_to_rad(20.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, head) > 0.01, "the jaw moved: %f" % _max_move(rest, posed, head))
	expect_near(_max_move(rest, posed, rear), 0.0, 0.0005, "the rest of the body stayed")
	f.queue_free()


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
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	var fams: Dictionary = _role_families(f)
	for role: String in fams:
		if role == "moray_eye":
			continue  # exception: a black eye, nothing to texture
		expect(fams[role] != "", "%s has a family" % role)
		expect(not role.begins_with("kelp_"), "%s is the moray's own role" % role)
	expect(fams["moray_skin"] == "smooth_skin", "the skin is smooth_skin: %s" % fams["moray_skin"])
	var skin: WorldRoleMaterial = _wm(f, "moray_skin")
	expect(skin.pattern != &"" and skin.surface.mask != null, "moray_skin has a pattern and a mask texture")
	expect(_has_rest_coords(f), "the eel carries rest-pose coordinates")
	f.free()
