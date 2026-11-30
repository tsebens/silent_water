extends TestCase
## The generated anglerfish (organics, M20): a rigged faceted model about 20 cm mouth to tail, centred, mouth toward +Z.

const SCENE: String = "res://assets/models/organics/anglerfish/anglerfish.tscn"
const ROLES: Array[String] = ["organic_umber", "organic_cavity", "infra_metal", "concrete"]
const TRIANGLE_BUDGET: int = 8000
const STATIC_SIZE: Vector3 = Vector3(0.084, 0.1462, 0.20)


func _meshes(n: Node, out: Array[MeshInstance3D]) -> void:
	var mi: MeshInstance3D = n as MeshInstance3D
	if mi != null and mi.mesh != null:
		out.append(mi)
	for c: Node in n.get_children():
		_meshes(c, out)


func test_bounds_are_centred_and_twenty_centimetres_long() -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var meshes: Array[MeshInstance3D] = []
	_meshes(root, meshes)
	expect(not meshes.is_empty(), "the scene has a mesh")
	var box: AABB = AABB()
	var first: bool = true
	for mi: MeshInstance3D in meshes:
		var b: AABB = root.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	expect_near(box.size.z, 0.20, 0.01, "about 20 cm mouth to tail along Z")
	expect_near(box.get_center().x, 0.0, 0.002, "centred in X")
	expect_near(box.get_center().y, 0.0, 0.002, "centred in Y")
	expect_near(box.get_center().z, 0.0, 0.002, "centred in Z")
	root.queue_free()


func test_surfaces_use_only_palette_roles_and_stay_in_budget() -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var meshes: Array[MeshInstance3D] = []
	_meshes(root, meshes)
	var tris: int = 0
	var seen: Array[String] = []
	for mi: MeshInstance3D in meshes:
		for s: int in mi.mesh.get_surface_count():
			var arr: Array = mi.mesh.surface_get_arrays(s)
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			tris += (idx as PackedInt32Array).size() / 3 if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
			var m: Material = mi.mesh.surface_get_material(s)
			expect(m != null and m.resource_name in ROLES, "surface %d uses an anglerfish palette role" % s)
			if m != null:
				seen.append(m.resource_name)
	for r: String in ROLES:
		expect(seen.has(r), "the model has a %s surface" % r)
	expect(tris > 0 and tris <= TRIANGLE_BUDGET, "%d triangles, within %d" % [tris, TRIANGLE_BUDGET])
	root.queue_free()


const BONES: Array[String] = ["head", "spine0", "spine1", "spine2", "spine3", "tail", "jaw", "lure0", "lure1", "lure2",
		"pectoral_l", "pectoral_r", "dorsal", "ventral"]


func _skeleton(root: Node3D) -> Skeleton3D:
	return root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_has_named_bones_and_a_skinned_mesh() -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var sk: Skeleton3D = _skeleton(root)
	expect(sk != null, "a Skeleton3D")
	for b: String in BONES:
		expect(sk.find_bone(b) >= 0, "bone %s" % b)
	expect(sk.get_bone_parent(sk.find_bone("tail")) == sk.find_bone("spine3"), "tail is the last spine child")
	expect(sk.get_bone_parent(sk.find_bone("jaw")) == sk.find_bone("head"), "the jaw hangs from the head")
	expect(sk.get_bone_parent(sk.find_bone("lure1")) == sk.find_bone("lure0"), "the lure is a chain")
	var skinned: int = 0
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).skin != null:
			skinned += 1
	expect(skinned >= 1, "a skinned mesh")
	root.queue_free()


func test_bounds_at_rest_match_the_static_model() -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var meshes: Array[MeshInstance3D] = []
	_meshes(root, meshes)
	var box: AABB = AABB()
	var first: bool = true
	for mi: MeshInstance3D in meshes:
		var b: AABB = root.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	# the unrigged model's bounds (metres): X, Y, Z extent
	expect_near(box.size.x, STATIC_SIZE.x, 0.002, "width as the static model")
	expect_near(box.size.y, STATIC_SIZE.y, 0.002, "height as the static model")
	expect_near(box.size.z, STATIC_SIZE.z, 0.002, "length as the static model")
	root.queue_free()


func test_turning_the_jaw_opens_the_mouth_and_leaves_the_skull() -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var sk: Skeleton3D = _skeleton(root)
	var jaw: int = sk.find_bone("jaw")
	var head: int = sk.find_bone("head")
	var head0: Transform3D = sk.get_bone_global_pose(head)
	var s0: Transform3D = sk.get_bone_global_pose(sk.find_bone("spine0"))
	var hinge0: Vector3 = sk.get_bone_global_pose(jaw).origin
	# a point on the lower jaw's chin, 10 cm ahead of the hinge along the bone's forward axis
	var chin_local: Vector3 = Vector3(0.0, 0.0, 0.10)
	var chin0: Vector3 = sk.get_bone_global_pose(jaw) * chin_local
	sk.set_bone_pose_rotation(jaw, Quaternion(Vector3.RIGHT, deg_to_rad(25.0)))
	var chin1: Vector3 = sk.get_bone_global_pose(jaw) * chin_local
	expect(chin1.y < chin0.y - 0.02, "the chin dropped: %f -> %f" % [chin0.y, chin1.y])
	expect_near(sk.get_bone_global_pose(jaw).origin.distance_to(hinge0), 0.0, 0.0001, "the hinge stayed")
	expect_near(sk.get_bone_global_pose(head).origin.distance_to(head0.origin), 0.0, 0.0001, "the skull stayed")
	expect(sk.get_bone_global_pose(head).basis.is_equal_approx(head0.basis), "the skull did not turn")
	expect_near(sk.get_bone_global_pose(sk.find_bone("spine0")).origin.distance_to(s0.origin), 0.0, 0.0001, "the spine stayed")
	root.queue_free()


func test_bending_a_lure_bone_moves_the_bulb() -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var sk: Skeleton3D = _skeleton(root)
	var bulb: int = sk.find_bone("lure2")
	var bulb0: Vector3 = sk.get_bone_global_pose(bulb).origin
	var tip0: Vector3 = sk.get_bone_global_pose(bulb) * Vector3(0.0, 0.0, 0.03)
	sk.set_bone_pose_rotation(sk.find_bone("lure1"), Quaternion(Vector3.RIGHT, deg_to_rad(30.0)))
	expect(sk.get_bone_global_pose(bulb).origin.distance_to(bulb0) > 0.002, "the last lure bone moved")
	expect((sk.get_bone_global_pose(bulb) * Vector3(0.0, 0.0, 0.03)).distance_to(tip0) > 0.005, "the bulb end moved")
	root.queue_free()
