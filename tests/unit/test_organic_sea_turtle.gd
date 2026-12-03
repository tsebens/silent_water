extends TestCase
## The sea turtle scene: a rigged smooth-shaded green sea turtle, no script, about 1 m long, front (head) toward +Z.

const SCENE: String = "res://assets/models/organics/sea_turtle/sea_turtle.tscn"

const BONES: Array[String] = ["shell", "neck", "head", "front_l0", "front_l1", "front_r0", "front_r1", "rear_l", "rear_r"]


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
	expect(ps != null, "sea turtle scene loads")
	var f: Node3D = ps.instantiate() as Node3D
	runner.add_child(f)
	expect(f.get_script() == null, "root has no script")
	f.queue_free()


func test_length_and_centring() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var b: AABB = _body_box(f)
	expect(b.size.z > 0.9 and b.size.z < 1.1, "about 1 m long: %f" % b.size.z)
	expect(b.size.y < 0.5, "a low body: %f" % b.size.y)
	expect(b.size.x > 0.7, "the flippers reach out: %f" % b.size.x)
	expect_near(b.get_center().x, 0.0, 0.02, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.02, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.02, "centred in Z")
	f.queue_free()


func test_head_is_plus_z() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	# the narrow head is the front end; behind the shell only the small rear flippers reach
	var wide_front: float = 0.0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.4:
					wide_front = maxf(wide_front, absf(p.x))
	expect(wide_front < 0.12, "only the head reaches the front (%f)" % wide_front)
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
	expect(sk.get_bone_parent(sk.find_bone("head")) == sk.find_bone("neck"), "the head hangs off the neck")
	expect(sk.get_bone_parent(sk.find_bone("front_l1")) == sk.find_bone("front_l0"), "front flipper is a two-bone chain")
	f.queue_free()


func test_bones_move_their_parts() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var rest: PackedVector3Array = _skinned_points(f, sk)
	expect(rest.size() > 100, "skinned vertices read back")
	var nose: Callable = func(p: Vector3) -> bool: return p.z > 0.45
	var left_front: Callable = func(p: Vector3) -> bool: return p.x > 0.38 and p.z > -0.1
	var right_front: Callable = func(p: Vector3) -> bool: return p.x < -0.38 and p.z > -0.1
	var shell_mid: Callable = func(p: Vector3) -> bool: return absf(p.x) < 0.1 and p.z > -0.2 and p.z < 0.1
	var left_rear: Callable = func(p: Vector3) -> bool: return p.x > 0.15 and p.z < -0.4
	# the head bone swings the nose and leaves the shell
	sk.set_bone_pose_rotation(sk.find_bone("head"), Quaternion(Vector3.UP, deg_to_rad(30.0)))
	var posed: PackedVector3Array = _skinned_points(f, sk)
	expect(_max_move(rest, posed, nose) > 0.04, "the nose moved: %f" % _max_move(rest, posed, nose))
	expect_near(_max_move(rest, posed, shell_mid), 0.0, 0.0005, "the shell stayed")
	# a front flipper's second bone moves its own tip only
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("front_l1"), Quaternion(Vector3.BACK, deg_to_rad(30.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, left_front) > 0.04, "the left front flipper moved: %f" % _max_move(rest, posed, left_front))
	expect_near(_max_move(rest, posed, right_front), 0.0, 0.0005, "the right front flipper stayed")
	expect_near(_max_move(rest, posed, shell_mid), 0.0, 0.0005, "the shell stayed")
	expect_near(_max_move(rest, posed, nose), 0.0, 0.0005, "the nose stayed")
	# a rear flipper bone moves that flipper only
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("rear_l"), Quaternion(Vector3.RIGHT, deg_to_rad(30.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, left_rear) > 0.02, "the left rear flipper moved: %f" % _max_move(rest, posed, left_rear))
	expect_near(_max_move(rest, posed, left_front), 0.0, 0.0005, "the front flipper stayed")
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


func test_every_surface_has_a_family_skin_smooth_and_shell_worn() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	var fams: Dictionary = _role_families(f)
	for role: String in fams:
		if role == "turtle_eye":
			continue  # exception: a black eye, nothing to texture
		expect(fams[role] != "", "%s has a family" % role)
		expect(not role.begins_with("kelp_"), "%s is the turtle's own role" % role)
	expect(fams["turtle_skin"] == "smooth_skin", "the skin is smooth_skin: %s" % fams["turtle_skin"])
	expect(fams["turtle_shell"] == "shell", "the carapace is shell: %s" % fams["turtle_shell"])
	var shell: WorldRoleMaterial = _wm(f, "turtle_shell")
	expect(shell.pattern != &"" and shell.surface.mask != null, "turtle_shell has a worn-edge speckle pattern")
	expect(_has_rest_coords(f), "the turtle carries rest-pose coordinates")
	f.free()
