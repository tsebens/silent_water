extends TestCase
## The stingray scene: a rigged smooth-shaded stingray, no script, about 80 cm across the wings, front toward +Z.

const SCENE: String = "res://assets/models/organics/stingray/stingray.tscn"
const FAMILY: Dictionary = {"stingray_back": "smooth_skin", "stingray_belly": "smooth_skin", "stingray_barb": "smooth_skin"}
## Roles with no family surface: glossy eyes.
const EXCEPTIONS: Dictionary = {"stingray_eye": "glossy eye"}
const BONES: Array[String] = ["spine0", "spine1", "spine2", "spine3", "spine4", "spine5", "tail0", "tail1", "tail2", "tail3",
		"tail4", "wing_l0", "wing_l1", "wing_l2", "wing_l3", "wing_r0", "wing_r1", "wing_r2", "wing_r3"]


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
	expect(ps != null, "stingray scene loads")
	var f: Node3D = ps.instantiate() as Node3D
	runner.add_child(f)
	expect(f.get_script() == null, "root has no script")
	f.queue_free()


func test_wingspan_and_centring() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var b: AABB = _body_box(f)
	expect(b.size.x > 0.72 and b.size.x < 0.88, "about 80 cm across the wings: %f" % b.size.x)
	expect(b.size.y < 0.24, "flat: %f" % b.size.y)
	expect(b.size.z > b.size.x, "the whip tail makes it longer than wide")
	expect_near(b.get_center().x, 0.0, 0.02, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.02, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.02, "centred in Z")
	f.queue_free()


func test_front_is_plus_z() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	# the wings are in the +Z half, the thin tail in the -Z half
	var wide_front: float = 0.0
	var wide_back: float = 0.0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.0:
					wide_front = maxf(wide_front, absf(p.x))
				elif p.z < -0.35:
					wide_back = maxf(wide_back, absf(p.x))
	expect(wide_front > 0.35, "wings in the front half (%f)" % wide_front)
	expect(wide_back < 0.05, "only the tail behind (%f)" % wide_back)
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


func test_has_named_bones_and_a_skinned_mesh() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	expect(sk != null, "a Skeleton3D")
	for b: String in BONES:
		expect(sk.find_bone(b) >= 0, "bone %s" % b)
	expect(sk.get_bone_parent(sk.find_bone("tail0")) == sk.find_bone("spine5"), "the tail chain roots on the spine")
	expect(sk.get_bone_parent(sk.find_bone("wing_l0")) == sk.find_bone("spine3"), "the wing chain roots on the spine")
	f.queue_free()


func test_spine_wing_and_tail_bones_move_their_parts() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var rest: PackedVector3Array = _skinned_points(f, sk)
	expect(rest.size() > 100, "skinned vertices read back")
	var nose: Callable = func(p: Vector3) -> bool: return p.z > 0.45 and absf(p.x) < 0.07
	var tail_tip: Callable = func(p: Vector3) -> bool: return p.z < -0.5
	var left_wing: Callable = func(p: Vector3) -> bool: return p.x > 0.3
	var right_wing: Callable = func(p: Vector3) -> bool: return p.x < -0.3
	# a spine bone bends the tail but leaves the nose
	sk.set_bone_pose_rotation(sk.find_bone("spine3"), Quaternion(Vector3.UP, deg_to_rad(25.0)))
	var posed: PackedVector3Array = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_tip) > 0.05, "the tail followed the spine: %f" % _max_move(rest, posed, tail_tip))
	expect_near(_max_move(rest, posed, nose), 0.0, 0.0005, "the nose stayed")
	# a wing bone flaps its own wing tip only
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("wing_l1"), Quaternion(Vector3.BACK, deg_to_rad(30.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, left_wing) > 0.03, "the left wing moved: %f" % _max_move(rest, posed, left_wing))
	expect_near(_max_move(rest, posed, right_wing), 0.0, 0.0005, "the right wing stayed")
	expect_near(_max_move(rest, posed, tail_tip), 0.0, 0.0005, "the tail stayed")
	# a tail bone swings the tail tip and not the body
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("tail1"), Quaternion(Vector3.UP, deg_to_rad(30.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_tip) > 0.05, "the tail tip moved: %f" % _max_move(rest, posed, tail_tip))
	expect_near(_max_move(rest, posed, left_wing), 0.0, 0.0005, "the wings stayed")
	expect_near(_max_move(rest, posed, nose), 0.0, 0.0005, "the nose stayed")
	f.queue_free()


const SURFACES: String = "res://assets/palette/textures/%s/%s.tres"


## True when `s` is the family's surface or the asset's own tuning of it: the same textures, its own tiling.
func _is_family(s: RoleSurface, family: String) -> bool:
	var f: RoleSurface = load(SURFACES % [family, family]) as RoleSurface
	return s != null and s.detail == f.detail and s.normal == f.normal and s.roughness == f.roughness and s.mask == f.mask \
			and s.orientation == f.orientation


## Every role the scene's surfaces use, by name.
func _roles_used(root: Node) -> Dictionary:
	var out: Dictionary = {}
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		for s: int in range(mi.mesh.get_surface_count()):
			var m: WorldRoleMaterial = mi.mesh.surface_get_material(s) as WorldRoleMaterial
			if m != null:
				out[m.resource_name] = m
	return out


func test_every_role_has_its_family_surface() -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var used: Dictionary = _roles_used(root)
	for role: String in FAMILY:
		expect(used.has(role), "the scene uses %s" % role)
	for role: String in used:
		var m: WorldRoleMaterial = used[role]
		if EXCEPTIONS.has(role):
			expect(m.surface == null, "%s is a documented exception (%s)" % [role, EXCEPTIONS[role]])
		else:
			expect(FAMILY.has(role), "%s has a family" % role)
			if FAMILY.has(role):
				expect(_is_family(m.surface, FAMILY[role]), "%s takes the %s surface" % [role, FAMILY[role]])
	root.queue_free()
