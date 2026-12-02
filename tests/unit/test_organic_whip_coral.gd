extends TestCase
## The whip coral scene: a rigged clump up to 1.5 m tall, base on Y=0, centred on X/Z.

const SCENE: String = "res://assets/models/organics/whip_coral/whip_coral.tscn"


func _box(n: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _make() -> Node3D:
	var s: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(s)
	return s


func test_loads_with_no_script() -> void:
	var s: Node3D = _make()
	expect(s != null, "scene loads")
	for n: Node in [s] + s.find_children("*", "", true, false):
		expect(n.get_script() == null, "no script on %s" % n.name)
	s.queue_free()


func test_about_1_4_m_tall() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.y > 1.3 and b.size.y <= 1.5, "about 1.4 m tall, at most 1.5: %f" % b.size.y)
	expect(b.size.x < 1.0 and b.size.z < 1.0, "under 1 m across")
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.12, "centred in X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.12, "centred in Z")
	s.queue_free()


func test_base_on_the_floor() -> void:
	var s: Node3D = _make()
	expect_near(_box(s).position.y, 0.0, 0.001, "lowest point on Y=0")
	s.queue_free()


func _skel(root: Node3D) -> Skeleton3D:
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	expect_eq(found.size(), 1)
	return found[0] as Skeleton3D


func test_skeleton_has_the_named_bones() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skel(s)
	expect_eq(sk.get_bone_count(), 41)
	expect(sk.find_bone("root") >= 0, "root bone")
	for k: int in 8:
		for i: int in 5:
			var b: int = sk.find_bone("s%d_%d" % [k, i])
			expect(b >= 0, "bone s%d_%d" % [k, i])
			expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "root" if i == 0 else "s%d_%d" % [k, i - 1])
	s.queue_free()


## Mean position of the skinned vertices wholly bound to the tip bone of stalk `k`, under the current pose.
func _skinned_mean(mi: MeshInstance3D, sk: Skeleton3D, k: int) -> Vector3:
	var skin: Skin = mi.skin
	var first: int = sk.find_bone("s%d_0" % k)
	var sum: Vector3 = Vector3.ZERO
	var n: int = 0
	for sf: int in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(sf)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for i: int in verts.size():
			var top: int = bones[i * 4]
			var nm: String = skin.get_bind_name(top)
			if nm != "s%d_4" % k or weights[i * 4] < 0.99:
				continue
			var xf: Transform3D = sk.get_bone_global_pose(sk.find_bone(nm)) * skin.get_bind_pose(top)
			sum += xf * verts[i]
			n += 1
	return sum / float(maxi(n, 1))


func test_moving_a_bone_moves_its_part() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skel(s)
	var mi: MeshInstance3D = s.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var before: Vector3 = _skinned_mean(mi, sk, 3)
	var other: Vector3 = _skinned_mean(mi, sk, 5)
	sk.set_bone_pose_rotation(sk.find_bone("s3_1"), Quaternion(Vector3(0.0, 0.0, 1.0), -0.5))
	var after: Vector3 = _skinned_mean(mi, sk, 3)
	expect(after.distance_to(before) > 0.01, "bending s3_1 moves stalk 3's tip: %s -> %s" % [before, after])
	expect(_skinned_mean(mi, sk, 5).is_equal_approx(other), "another stalk stays put")
	s.queue_free()


func test_surfaces_are_porous_with_polyp_dappling() -> void:
	var s: Node3D = _make()
	var roles: Array[String] = []
	for m: Node in s.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (m as MeshInstance3D).mesh
		for i: int in mesh.get_surface_count():
			var mat: WorldRoleMaterial = mesh.surface_get_material(i) as WorldRoleMaterial
			expect(mat != null, "surface %d has a world role material" % i)
			if mat == null:
				continue
			roles.append(mat.resource_name)
			expect(mat.surface != null, "%s has a surface" % mat.resource_name)
			if mat.surface == null:
				continue
			expect(mat.surface.resource_path.ends_with("/porous.tres"), "%s is porous" % mat.resource_name)
			expect(mat.surface.tiling > 0.0, "%s tiling" % mat.resource_name)
			for v: float in [mat.surface.detail_strength, mat.surface.normal_strength / 2.0, mat.surface.roughness_strength]:
				expect(v >= 0.0 and v <= 1.0, "%s strengths in 0..1" % mat.resource_name)
			if ['whip_coral_stalk'].has(mat.resource_name):
				expect(mat.pattern != &"", "%s has a pattern swatch" % mat.resource_name)
	for r: String in ['whip_coral_stalk', 'whip_coral_base']:
		expect(roles.has(r), "role %s present: %s" % [r, roles])
	s.queue_free()
