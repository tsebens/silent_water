extends TestCase
## The blue tang scene: a smooth-shaded rigged fish, no script, about 25 cm long, nose toward +Z.

const SCENE: String = "res://assets/models/organics/blue_tang/blue_tang.tscn"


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
	expect(ps != null, "blue tang scene loads")
	var h: Node3D = ps.instantiate() as Node3D
	runner.add_child(h)
	expect(h.get_script() == null, "root has no script")
	for n: Node in h.find_children("*", "Node", true, false):
		expect(n.get_script() == null, "no script on %s" % n.name)
	h.queue_free()


func test_length_and_centring() -> void:
	var h: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(h)
	var b: AABB = _body_box(h)
	expect(b.size.z > 0.24 and b.size.z < 0.26, "about 25 cm long: %f" % b.size.z)
	expect(b.size.z > b.size.x and b.size.z > b.size.y, "longest along Z")
	expect_near(b.get_center().x, 0.0, 0.005, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.005, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.005, "centred in Z")
	h.queue_free()

func test_nose_toward_plus_z() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	# the tail's fork is tall at the -Z end; the nose end narrows to a point
	var nose_h: float = 0.0
	var tail_h: float = 0.0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.115:
					nose_h = maxf(nose_h, absf(p.y))
				elif p.z < -0.115:
					tail_h = maxf(tail_h, absf(p.y))
	expect(tail_h > nose_h, "the tail fork at -Z is taller than the nose end (%f vs %f)" % [tail_h, nose_h])
	f.queue_free()


func test_blue_black_and_yellow_surfaces() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var surfaces: int = 0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		surfaces += (n as MeshInstance3D).mesh.get_surface_count()
	expect(surfaces >= 3, "blue, black and yellow role surfaces: %d" % surfaces)
	f.queue_free()


const BONES: Array[String] = ["spine0", "spine1", "spine2", "spine3", "spine4", "tail", "dorsal", "anal", "pectoral_l", "pectoral_r"]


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


func test_has_named_bones_and_a_skinned_mesh() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	expect(sk != null, "a Skeleton3D")
	for b: String in BONES:
		expect(sk.find_bone(b) >= 0, "bone %s" % b)
	expect(sk.get_bone_parent(sk.find_bone("tail")) == sk.find_bone("spine4"), "tail is the last spine child")
	var skinned: int = 0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).skin != null:
			skinned += 1
	expect(skinned >= 1, "a skinned mesh")
	f.queue_free()


func test_spine_bone_moves_the_tail_not_the_head() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var tail: int = sk.find_bone("tail")
	var head: int = sk.find_bone("spine0")
	var tail0: Vector3 = sk.get_bone_global_pose(tail).origin
	var head0: Vector3 = sk.get_bone_global_pose(head).origin
	sk.set_bone_pose_rotation(sk.find_bone("spine2"), Quaternion(Vector3.UP, deg_to_rad(30.0)))
	expect((sk.get_bone_global_pose(tail).origin - tail0).length() > 0.01, "the tail moved")
	expect_near((sk.get_bone_global_pose(head).origin - head0).length(), 0.0, 0.0001, "the head stayed")
	f.queue_free()


func test_tail_and_pectoral_bones_move_their_fins() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var rest: PackedVector3Array = _skinned_points(f, sk)
	expect(rest.size() > 100, "skinned vertices read back")
	var tail_fin: Callable = func(p: Vector3) -> bool: return p.z < -0.1
	var head: Callable = func(p: Vector3) -> bool: return p.z > 0.09
	var left_fin: Callable = func(p: Vector3) -> bool: return p.x > 0.0
	var right_fin: Callable = func(p: Vector3) -> bool: return p.x < 0.0
	# the tail bone swings the tail fin and leaves the head alone
	sk.set_bone_pose_rotation(sk.find_bone("tail"), Quaternion(Vector3.UP, deg_to_rad(40.0)))
	var posed: PackedVector3Array = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_fin) > 0.02, "the tail fin moved: %f" % _max_move(rest, posed, tail_fin))
	expect_near(_max_move(rest, posed, head), 0.0, 0.0005, "the head stayed")
	# a spine bone bends the rear body but not the nose
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("spine2"), Quaternion(Vector3.UP, deg_to_rad(25.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_fin) > 0.02, "the tail followed the spine bend")
	expect_near(_max_move(rest, posed, head), 0.0, 0.0005, "the nose stayed")
	# a pectoral bone moves its own fin only
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("pectoral_l"), Quaternion(Vector3.RIGHT, deg_to_rad(60.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, left_fin) > 0.006, "the left pectoral moved: %f" % _max_move(rest, posed, left_fin))
	expect_near(_max_move(rest, posed, right_fin), 0.0, 0.0005, "the right pectoral stayed")
	expect_near(_max_move(rest, posed, tail_fin), 0.0, 0.0005, "the tail stayed")
	f.queue_free()
