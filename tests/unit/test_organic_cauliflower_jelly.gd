extends TestCase
## The cauliflower jelly scene: a static bell about 40 cm across, centred on X/Z, no script.

const SCENE: String = "res://assets/models/organics/cauliflower_jelly/cauliflower_jelly.tscn"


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


func test_bounds_match_the_stated_size() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.x > 0.38 and b.size.x < 0.44, "about 40 cm in X: %f" % b.size.x)
	expect(b.size.z > 0.38 and b.size.z < 0.44, "about 40 cm in Z: %f" % b.size.z)
	expect(b.size.y > 0.3 and b.size.y < 0.7, "bell, arms and filaments: %f tall" % b.size.y)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.005, "centred in X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.005, "centred in Z")
	s.queue_free()


func _skel(root: Node3D) -> Skeleton3D:
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	expect_eq(found.size(), 1)
	return found[0] as Skeleton3D


func test_skeleton_has_the_named_bones() -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skel(s)
	expect_eq(sk.get_bone_count(), 1 + 12 + 6 * 2 + 3 * 2)
	expect(sk.find_bone("root") >= 0, "root bone")
	for k: int in 12:
		var b: int = sk.find_bone("rim_%d" % k)
		expect(b >= 0, "bone rim_%d" % k)
		expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "root")
	for prefix: String in ["arm0_", "arm1_", "arm2_", "arm3_", "arm4_", "arm5_", "fil0_", "fil1_", "fil2_"]:
		for i: int in 2:
			var b: int = sk.find_bone("%s%d" % [prefix, i])
			expect(b >= 0, "bone %s%d" % [prefix, i])
			expect_eq(sk.get_bone_name(sk.get_bone_parent(b)), "root" if i == 0 else "%s%d" % [prefix, i - 1])
	s.queue_free()


## Mean position of the skinned vertices that satisfy `pick` (given the rest vertex), under the skeleton's current pose.
func _skinned_mean(mi: MeshInstance3D, sk: Skeleton3D, pick: Callable) -> Vector3:
	var skin: Skin = mi.skin
	var sum: Vector3 = Vector3.ZERO
	var n: int = 0
	for s: int in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for i: int in verts.size():
			if not (pick.call(verts[i]) as bool):
				continue
			var p: Vector3 = Vector3.ZERO
			for j: int in 4:
				var w: float = weights[i * 4 + j]
				if w > 0.0:
					var idx: int = bones[i * 4 + j]
					var b: int = skin.get_bind_bone(idx) if skin.get_bind_bone(idx) >= 0 else sk.find_bone(skin.get_bind_name(idx))
					p += w * (sk.get_bone_global_pose(b) * skin.get_bind_pose(idx) * verts[i])
			sum += p
			n += 1
	expect(n > 0, "some vertices picked")
	return sum / float(maxi(n, 1))


## Bend `bone` about Z and check the vertices picked by `pick` move.
func _moves(bone: String, pick: Callable) -> void:
	var s: Node3D = _make()
	var sk: Skeleton3D = _skel(s)
	var mi: MeshInstance3D = s.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var before: Vector3 = _skinned_mean(mi, sk, pick)
	sk.set_bone_pose_rotation(sk.find_bone(bone), Quaternion(Vector3(0.0, 0.0, 1.0), 0.6))
	var after: Vector3 = _skinned_mean(mi, sk, pick)
	expect(before.distance_to(after) > 0.005, "bending %s moves its part: %s -> %s" % [bone, before, after])
	s.queue_free()


func test_moving_the_rim_moves_the_bell_edge() -> void:
	_moves("rim_0", func(v: Vector3) -> bool: return v.x > 0.17 and absf(v.z) < 0.02 and v.y > -0.1)
	_moves("rim_6", func(v: Vector3) -> bool: return v.x < -0.17 and absf(v.z) < 0.02 and v.y > -0.1)


func test_moving_an_arm_bone_moves_the_arm() -> void:
	# the arms hang at 80 mm from the axis; arm0 points along +X
	_moves("arm0_1", func(v: Vector3) -> bool: return v.y < -0.03 and v.y > -0.1 and v.x > 0.05 and absf(v.z) < 0.03)


func test_moving_a_filament_chain_moves_the_filaments() -> void:
	_moves("fil0_1", func(v: Vector3) -> bool: return v.y < -0.1)


const FAMILY: Dictionary = {"cauliflower_bell": "gelatinous", "cauliflower_arm": "gelatinous", "cauliflower_tip": "gelatinous", "cauliflower_filament": "gelatinous"}
## Translucency, glow and double-sidedness the roles' predecessors had: [opacity, glow, double_sided] (M28.17).
const KEPT: Dictionary = {"cauliflower_bell": [1.0, &"", false], "cauliflower_arm": [1.0, &"", false], "cauliflower_tip": [1.0, &"", false], "cauliflower_filament": [1.0, &"", false]}


func test_every_role_has_its_family_surface() -> void:
	var a: Node3D = _make()
	var used: Dictionary = {}
	for n: Node in a.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		for i: int in mi.mesh.get_surface_count():
			var m: WorldRoleMaterial = mi.mesh.surface_get_material(i) as WorldRoleMaterial
			if m != null:
				used[m.resource_name] = m
	for role: String in FAMILY:
		expect(used.has(role), "the scene uses %s" % role)
	for role: String in used:
		expect(FAMILY.has(role), "%s has a family" % role)
		if not FAMILY.has(role):
			continue
		var m: WorldRoleMaterial = used[role]
		var f: RoleSurface = load("res://assets/palette/textures/%s/%s.tres" % [FAMILY[role], FAMILY[role]]) as RoleSurface
		expect(m.surface != null and m.surface.detail == f.detail and m.surface.mask == f.mask, "%s takes the %s surface" % [role, FAMILY[role]])
		var k: Array = KEPT[role]
		expect_near(m.opacity, k[0], 0.0001, "%s opacity kept" % role)
		expect(m.glow == k[1], "%s glow kept" % role)
		expect(m.double_sided == k[2], "%s double-sided kept" % role)
	a.queue_free()
