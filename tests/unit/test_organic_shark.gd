extends TestCase
## The shark scene: a static smooth-shaded shark, no script, about 1.8 m long, nose toward +Z.

const SCENE: String = "res://assets/models/organics/shark/shark.tscn"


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
	expect(ps != null, "shark scene loads")
	var f: Node3D = ps.instantiate() as Node3D
	runner.add_child(f)
	expect(f.get_script() == null, "root has no script")
	f.queue_free()


func test_length_and_centring() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var b: AABB = _body_box(f)
	expect(b.size.z > 1.7 and b.size.z < 1.9, "about 1.8 m long: %f" % b.size.z)
	expect(b.size.z > b.size.x and b.size.z > b.size.y, "longest along Z")
	expect_near(b.get_center().x, 0.0, 0.02, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.02, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.02, "centred in Z")
	f.queue_free()


func test_nose_toward_plus_z() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	# the dorsal fin and tail make the tail half taller than the slim nose half
	var tall_front: float = 0.0
	var tall_back: float = 0.0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.45:
					tall_front = maxf(tall_front, absf(p.y))
				elif p.z < -0.45:
					tall_back = maxf(tall_back, absf(p.y))
	expect(tall_back > tall_front, "the tail half (-Z) is taller than the nose half (%f vs %f)" % [tall_back, tall_front])
	f.queue_free()


const BONES: Array[String] = ["spine0", "spine1", "spine2", "spine3", "spine4", "tail", "dorsal", "pectoral_l", "pectoral_r"]


func _skeleton(f: Node3D) -> Skeleton3D:
	return f.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _skinned_mesh(f: Node3D) -> MeshInstance3D:
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).skin != null:
			return n as MeshInstance3D
	return null


## The highest posed vertex (Y) among the skinned vertices whose rest position passes `region`.
func _posed(f: Node3D, region: Callable) -> Vector3:
	var sk: Skeleton3D = _skeleton(f)
	var m: MeshInstance3D = _skinned_mesh(f)
	var skin: Skin = m.skin
	var best: Vector3 = Vector3.ZERO
	var found: bool = false
	for i: int in range(m.mesh.get_surface_count()):
		var arrays: Array = m.mesh.surface_get_arrays(i)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for v: int in range(verts.size()):
			var p: Vector3 = Vector3.ZERO
			for k: int in range(4):
				var w: float = weights[v * 4 + k]
				if w <= 0.0:
					continue
				var b: int = skin.get_bind_bone(bones[v * 4 + k])
				if b < 0:
					b = sk.find_bone(skin.get_bind_name(bones[v * 4 + k]))
				p += w * (sk.get_bone_global_pose(b) * skin.get_bind_pose(bones[v * 4 + k]) * verts[v])
			if region.call(verts[v]) and (not found or p.y > best.y):
				best = p
				found = true
	return best


func test_has_named_bones_and_a_skinned_mesh() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	expect(sk != null, "a Skeleton3D")
	for b: String in BONES:
		expect(sk.find_bone(b) >= 0, "bone %s" % b)
	expect(sk.get_bone_parent(sk.find_bone("tail")) == sk.find_bone("spine4"), "tail is the last spine child")
	expect(_skinned_mesh(f) != null, "a skinned mesh")
	f.queue_free()


func test_spine_bone_moves_the_tail_not_the_nose() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var tail0: Vector3 = sk.get_bone_global_pose(sk.find_bone("tail")).origin
	var head0: Vector3 = sk.get_bone_global_pose(sk.find_bone("spine0")).origin
	sk.set_bone_pose_rotation(sk.find_bone("spine2"), Quaternion(Vector3.UP, deg_to_rad(30.0)))
	expect((sk.get_bone_global_pose(sk.find_bone("tail")).origin - tail0).length() > 0.05, "the tail moved")
	expect_near((sk.get_bone_global_pose(sk.find_bone("spine0")).origin - head0).length(), 0.0, 0.0001, "the head stayed")
	f.queue_free()


func test_tail_bone_swings_the_tail_fin() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var tail_fin: Callable = func(v: Vector3) -> bool: return v.z < -0.8
	var rest: Vector3 = _posed(f, tail_fin)
	sk.set_bone_pose_rotation(sk.find_bone("tail"), Quaternion(Vector3.UP, deg_to_rad(40.0)))
	var posed: Vector3 = _posed(f, tail_fin)
	expect(absf(posed.x - rest.x) > 0.05, "the tail fin swung sideways (%f -> %f)" % [rest.x, posed.x])
	f.queue_free()


func test_pectoral_bone_moves_its_fin_only() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var left: Callable = func(v: Vector3) -> bool: return v.x > 0.3
	var right: Callable = func(v: Vector3) -> bool: return v.x < -0.3
	var l0: Vector3 = _posed(f, left)
	var r0: Vector3 = _posed(f, right)
	sk.set_bone_pose_rotation(sk.find_bone("pectoral_l"), Quaternion(Vector3(0, 0, 1), deg_to_rad(40.0)))
	var l1: Vector3 = _posed(f, left)
	var r1: Vector3 = _posed(f, right)
	expect((l1 - l0).length() > 0.05, "the left pectoral moved")
	expect_near((r1 - r0).length(), 0.0, 0.0001, "the right pectoral stayed")
	f.queue_free()
