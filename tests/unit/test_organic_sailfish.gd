extends TestCase
## The sailfish scene: a rigged smooth-shaded sailfish, no script, about 2.5 m bill to tail, nose toward +Z.

const SCENE: String = "res://assets/models/organics/sailfish/sailfish.tscn"
const FAMILY: Dictionary = {"sailfish_back": "scales", "sailfish_belly": "scales", "sailfish_fin": "smooth_skin", "sailfish_sail": "smooth_skin"}
## Roles with no family surface: glossy eyes.
const EXCEPTIONS: Dictionary = {"sailfish_eye": "glossy eye"}
const BONES: Array[String] = ["spine0", "spine1", "spine2", "spine3", "spine4", "spine5", "tail", "dorsal", "pectoral_l",
		"pectoral_r", "pelvic_l", "pelvic_r"]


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
	expect(ps != null, "sailfish scene loads")
	var f: Node3D = ps.instantiate() as Node3D
	runner.add_child(f)
	expect(f.get_script() == null, "root has no script")
	f.queue_free()


func test_length_and_centring() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var b: AABB = _body_box(f)
	expect(b.size.z > 2.375 and b.size.z < 2.625, "about 2.5 m long: %f" % b.size.z)
	expect(b.size.z > 2.0 * b.size.y, "much longer than tall: %f" % b.size.y)
	expect(b.size.y > b.size.x, "the sail makes it taller than wide")
	expect_near(b.get_center().x, 0.0, 0.02, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.02, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.02, "centred in Z")
	f.queue_free()


func test_bill_is_plus_z_and_sail_is_up() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var front: AABB = AABB()
	var front_first: bool = true
	var top_z: float = 0.0
	var top_y: float = -INF
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.9:
					front = AABB(p, Vector3.ZERO) if front_first else front.expand(p)
					front_first = false
				if p.y > top_y:
					top_y = p.y
					top_z = p.z
	expect(not front_first and front.size.x < 0.05 and front.size.y < 0.05, "a thin bill in the front 0.35 m (%s)" % front.size)
	expect(top_y > 0.3, "the sail stands on the back (%f)" % top_y)
	expect(top_z < 0.8 and top_z > -0.6, "the sail is along the middle of the back (%f)" % top_z)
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
	expect(sk.get_bone_parent(sk.find_bone("tail")) == sk.find_bone("spine5"), "the tail is the last spine child")
	expect(sk.get_bone_parent(sk.find_bone("spine1")) == sk.find_bone("spine0"), "the spine is a chain")
	f.queue_free()


func test_spine_tail_sail_and_pectoral_bones_move_their_parts() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var rest: PackedVector3Array = _skinned_points(f, sk)
	expect(rest.size() > 100, "skinned vertices read back")
	var bill: Callable = func(p: Vector3) -> bool: return p.z > 1.0
	var tail_tip: Callable = func(p: Vector3) -> bool: return p.z < -1.1
	var sail: Callable = func(p: Vector3) -> bool: return p.y > 0.3 and absf(p.z) < 0.5
	var left_fin: Callable = func(p: Vector3) -> bool: return p.x > 0.15
	var right_fin: Callable = func(p: Vector3) -> bool: return p.x < -0.15
	# a spine bone bends the tail but leaves the bill
	sk.set_bone_pose_rotation(sk.find_bone("spine3"), Quaternion(Vector3.UP, deg_to_rad(25.0)))
	var posed: PackedVector3Array = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_tip) > 0.1, "the tail followed the spine: %f" % _max_move(rest, posed, tail_tip))
	expect_near(_max_move(rest, posed, bill), 0.0, 0.0005, "the bill stayed")
	# the tail bone swings the tail tip and leaves the bill and the sail
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("tail"), Quaternion(Vector3.UP, deg_to_rad(30.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_tip) > 0.05, "the tail tip moved: %f" % _max_move(rest, posed, tail_tip))
	expect_near(_max_move(rest, posed, bill), 0.0, 0.0005, "the bill stayed")
	expect_near(_max_move(rest, posed, sail), 0.0, 0.0005, "the sail stayed")
	# the sail bone moves the sail only
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("dorsal"), Quaternion(Vector3.BACK, deg_to_rad(20.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, sail) > 0.05, "the sail moved: %f" % _max_move(rest, posed, sail))
	expect_near(_max_move(rest, posed, tail_tip), 0.0, 0.0005, "the tail stayed")
	expect_near(_max_move(rest, posed, bill), 0.0, 0.0005, "the bill stayed")
	# a pectoral bone moves its own fin only
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("pectoral_l"), Quaternion(Vector3.BACK, deg_to_rad(30.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, left_fin) > 0.03, "the left pectoral moved: %f" % _max_move(rest, posed, left_fin))
	expect_near(_max_move(rest, posed, right_fin), 0.0, 0.0005, "the right pectoral stayed")
	expect_near(_max_move(rest, posed, sail), 0.0, 0.0005, "the sail stayed")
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
	for role: String in FAMILY:
		if FAMILY[role] == "scales" and used.has(role):
			expect((used[role] as WorldRoleMaterial).surface.orientation_axis().z < 0.0, "%s scales point tail-ward (-Z)" % role)
	root.queue_free()
