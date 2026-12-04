extends TestCase
## The lanternfish scene: a rigged smooth-shaded fish, no script, about 8 cm long, nose toward +Z.

const SCENE: String = "res://assets/models/organics/lanternfish/lanternfish.tscn"
const FAMILY: Dictionary = {"lanternfish_body": "scales", "lanternfish_fin": "smooth_skin", "lanternfish_photophore": "spotted_glow"}
## Roles with no family surface: glossy eyes, which a surface's bumps would only spoil.
const EXCEPTIONS: Dictionary = {"lanternfish_eye": "glossy eye", "lanternfish_pupil": "glossy pupil"}
const GLOWING: Array[String] = ["lanternfish_photophore"]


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
	expect(ps != null, "lanternfish scene loads")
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
	expect(b.size.z > 0.075 and b.size.z < 0.085, "about 8 cm long: %f" % b.size.z)
	expect(b.size.z > b.size.x and b.size.z > b.size.y, "longest along Z")
	expect_near(b.get_center().x, 0.0, 0.002, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.002, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.002, "centred in Z")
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
				if p.z > 0.037:
					nose_h = maxf(nose_h, absf(p.y))
				elif p.z < -0.037:
					tail_h = maxf(tail_h, absf(p.y))
	expect(tail_h > 0.0 and nose_h > 0.0, "both ends have geometry")
	expect(tail_h > 0.012, "the tail fork stands tall at -Z (%f)" % tail_h)
	f.queue_free()


func test_several_role_surfaces() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var surfaces: int = 0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		surfaces += (n as MeshInstance3D).mesh.get_surface_count()
	expect(surfaces >= 4, "body, fin, eye and light-spot role surfaces: %d" % surfaces)
	f.queue_free()


const BONES: Array[String] = ["spine0", "spine1", "spine2", "spine3", "spine4", "tail", "dorsal", "pectoral_l", "pectoral_r"]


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
	expect(sk.get_bone_parent(sk.find_bone("tail")) == sk.find_bone("spine4"), "the tail is the last spine child")
	expect(sk.get_bone_parent(sk.find_bone("spine1")) == sk.find_bone("spine0"), "the spine is a chain")
	f.queue_free()


func test_spine_tail_and_pectoral_bones_move_their_parts() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var rest: PackedVector3Array = _skinned_points(f, sk)
	expect(rest.size() > 100, "skinned vertices read back")
	var nose: Callable = func(p: Vector3) -> bool: return p.z > 0.03
	var tail_tip: Callable = func(p: Vector3) -> bool: return p.z < -0.04
	var left_fin: Callable = func(p: Vector3) -> bool: return p.x > 0.002 and p.z > 0.005 and p.z < 0.025
	var right_fin: Callable = func(p: Vector3) -> bool: return p.x < -0.002 and p.z > 0.005 and p.z < 0.025
	# a spine bone bends the tail but leaves the nose
	sk.set_bone_pose_rotation(sk.find_bone("spine2"), Quaternion(Vector3.UP, deg_to_rad(25.0)))
	var posed: PackedVector3Array = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_tip) > 0.005, "the tail followed the spine: %f" % _max_move(rest, posed, tail_tip))
	expect_near(_max_move(rest, posed, nose), 0.0, 0.0002, "the nose stayed")
	# the tail bone swings the tail tip only
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("tail"), Quaternion(Vector3.UP, deg_to_rad(30.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_tip) > 0.002, "the tail tip moved: %f" % _max_move(rest, posed, tail_tip))
	expect_near(_max_move(rest, posed, nose), 0.0, 0.0002, "the nose stayed")
	# a pectoral bone moves its own fin only
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("pectoral_l"), Quaternion(Vector3.BACK, deg_to_rad(30.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, left_fin) > 0.001, "the left pectoral moved: %f" % _max_move(rest, posed, left_fin))
	expect_near(_max_move(rest, posed, right_fin), 0.0, 0.0002, "the right pectoral stayed")
	expect_near(_max_move(rest, posed, tail_tip), 0.0, 0.0002, "the tail stayed")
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
	for role: String in GLOWING:
		expect((used[role] as WorldRoleMaterial).glow == &"light_photophore", "%s glows" % role)
		expect((used[role] as WorldRoleMaterial).surface.detail == (load(SURFACES % ["spotted_glow", "spotted_glow"]) as RoleSurface).detail, "%s uses the spotted-glow family" % role)
	root.queue_free()
