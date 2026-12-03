extends TestCase
## The squid scene: a static smooth-shaded squid, no script, about 0.5 m long, arms toward +Z.

const SCENE: String = "res://assets/models/organics/squid/squid.tscn"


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
	expect(ps != null, "squid scene loads")
	var f: Node3D = ps.instantiate() as Node3D
	runner.add_child(f)
	expect(f.get_script() == null, "root has no script")
	f.queue_free()


func test_length_and_centring() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var b: AABB = _body_box(f)
	expect(b.size.z > 0.475 and b.size.z < 0.525, "about 0.5 m long: %f" % b.size.z)
	expect(b.size.z > 2.0 * b.size.y, "much longer than tall: %f" % b.size.y)
	expect(b.size.z > 2.0 * b.size.x, "much longer than wide: %f" % b.size.x)
	expect_near(b.get_center().x, 0.0, 0.01, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.01, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.01, "centred in Z")
	f.queue_free()


func test_mantle_is_back_and_limbs_are_front() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var fwd: AABB = AABB()
	var fwd_first: bool = true
	var back_w: float = 0.0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.15:
					fwd = AABB(p, Vector3.ZERO) if fwd_first else fwd.expand(p)
					fwd_first = false
				if p.z < -0.1:
					back_w = maxf(back_w, absf(p.x))
	expect(not fwd_first and fwd.size.x < 0.1, "thin arms and tentacles at the front (%s)" % fwd.size)
	expect(back_w > 0.08, "the tail fins spread the rear (%f)" % back_w)
	f.queue_free()


const BONES: Array[String] = ["mantle", "head", "fin_l", "fin_r", "arm_0_0", "arm_0_1", "arm_7_1", "tentacle_l_0", "tentacle_l_2", "tentacle_r_2"]


func _skeleton(root: Node) -> Skeleton3D:
	return root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _vertex_extent(m: MeshInstance3D, sk: Skeleton3D) -> Dictionary:
	# per-vertex skinned positions: bind pose inverse times bone pose, weighted
	var skin: Skin = m.skin
	var result: Dictionary = {}
	for i: int in range(m.mesh.get_surface_count()):
		var arr: Array = m.mesh.surface_get_arrays(i)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var posed: PackedVector3Array = PackedVector3Array()
		for vi: int in range(verts.size()):
			var q: Vector3 = Vector3.ZERO
			for k: int in range(4):
				var w: float = weights[vi * 4 + k]
				if w <= 0.0:
					continue
				var j: int = bones[vi * 4 + k]
				var nm: String = skin.get_bind_name(j)
				var bi: int = sk.find_bone(nm) if nm != "" else skin.get_bind_bone(j)
				q += w * (sk.get_bone_global_pose(bi) * skin.get_bind_pose(j) * verts[vi])
			posed.append(q)
		result[i] = posed
	return result


func _bounds_of(m: MeshInstance3D, sk: Skeleton3D, surface_filter: Callable) -> AABB:
	var ex: Dictionary = _vertex_extent(m, sk)
	var b: AABB = AABB()
	var first: bool = true
	for k: Variant in ex:
		if not surface_filter.call(k):
			continue
		for v: Vector3 in (ex[k] as PackedVector3Array):
			b = AABB(v, Vector3.ZERO) if first else b.expand(v)
			first = false
	return b


func _surface_index(m: MeshInstance3D, role: String) -> int:
	for i: int in range(m.mesh.get_surface_count()):
		if m.mesh.surface_get_material(i).resource_name == role:
			return i
	return -1


func test_skeleton_has_the_named_bones() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	for n: String in BONES:
		expect(sk.find_bone(n) >= 0, "bone %s" % n)
	for k: int in range(8):
		expect(sk.find_bone("arm_%d_0" % k) >= 0, "arm %d" % k)
	expect(sk.get_bone_parent(sk.find_bone("mantle")) == -1, "mantle is the root")
	expect(sk.get_bone_parent(sk.find_bone("fin_l")) == sk.find_bone("mantle"), "fins hang off the mantle")
	var m: MeshInstance3D = f.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	expect(m.skin != null, "a skinned mesh")
	f.queue_free()


func test_moving_the_mantle_moves_the_body_and_the_arms() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var arm: int = sk.find_bone("arm_0_1")
	var before: Vector3 = sk.get_bone_global_pose(arm).origin
	sk.set_bone_pose_position(sk.find_bone("mantle"), sk.get_bone_rest(sk.find_bone("mantle")).origin + Vector3(0, 0.05, 0))
	expect_near((sk.get_bone_global_pose(arm).origin - before).y, 0.05, 0.001, "the arms ride the mantle")
	var m: MeshInstance3D = f.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var skin_i: int = _surface_index(m, "squid_skin")
	var b: AABB = _bounds_of(m, sk, func(i: Variant) -> bool: return i == skin_i)
	expect(b.get_center().y > 0.03, "the skinned body rose: %f" % b.get_center().y)
	f.queue_free()


func test_fin_bone_moves_the_fin_only() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var m: MeshInstance3D = f.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var fin_i: int = _surface_index(m, "squid_fin")
	var skin_i: int = _surface_index(m, "squid_skin")
	var fins: AABB = _bounds_of(m, sk, func(i: Variant) -> bool: return i == fin_i)
	var body: AABB = _bounds_of(m, sk, func(i: Variant) -> bool: return i == skin_i)
	sk.set_bone_pose_rotation(sk.find_bone("fin_l"), Quaternion(Vector3.FORWARD, deg_to_rad(40.0)))
	var fins2: AABB = _bounds_of(m, sk, func(i: Variant) -> bool: return i == fin_i)
	var body2: AABB = _bounds_of(m, sk, func(i: Variant) -> bool: return i == skin_i)
	expect(absf(fins2.size.y - fins.size.y) > 0.02, "the flapped fin rises: %f -> %f" % [fins.size.y, fins2.size.y])
	expect_near(body2.size.y, body.size.y, 0.001, "the body did not move")
	f.queue_free()


func test_tentacle_bone_moves_the_tentacle_tip() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var tip: int = sk.find_bone("tentacle_l_2")
	var before: Vector3 = sk.get_bone_global_pose(tip).origin
	var other: int = sk.find_bone("tentacle_r_2")
	var other_before: Vector3 = sk.get_bone_global_pose(other).origin
	sk.set_bone_pose_rotation(sk.find_bone("tentacle_l_0"), Quaternion(Vector3.UP, deg_to_rad(30.0)))
	expect((sk.get_bone_global_pose(tip).origin - before).length() > 0.03, "the tentacle tip swung")
	expect_near((sk.get_bone_global_pose(other).origin - other_before).length(), 0.0, 0.0001, "the other tentacle stayed")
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


func test_every_surface_has_a_family_and_the_skin_is_speckled() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	var fams: Dictionary = _role_families(f)
	for role: String in fams:
		if role == "octopus_eye":
			continue  # exception: a black pupil, nothing to texture
		expect(fams[role] == "smooth_skin", "%s has family smooth_skin: %s" % [role, fams[role]])
	var skin: WorldRoleMaterial = _wm(f, "squid_skin")
	expect(skin.pattern != &"" and skin.surface.mask != null, "squid_skin has a pattern and a mask texture")
	expect(_has_rest_coords(f), "the squid carries rest-pose coordinates")
	f.free()
