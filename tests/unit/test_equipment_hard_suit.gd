extends TestCase
## The hard suit: the scene loads, stands about 2.1 m tall on Y=0, is centred, carries the four crew-number anchors and an upper-arm band surface per arm.

const SCENE: String = "res://assets/models/equipment/hard_suit/hard_suit.tscn"
const ANCHORS: Array[String] = ["NumberChest", "NumberShoulderL", "NumberShoulderR", "NumberHelmetBack"]


func _make() -> Node3D:
	var s: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(s)
	return s


func _bounds(root: Node3D) -> AABB:
	var out: AABB = AABB()
	var first: bool = true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		var mi: MeshInstance3D = c as MeshInstance3D
		if mi != null:
			var b: AABB = root.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
			out = b if first else out.merge(b)
			first = false
		stack.append_array(c.get_children())
	return out


func test_anchors_exist() -> void:
	var s: Node3D = _make()
	for a: String in ANCHORS:
		expect(s.get_node_or_null(a) is Marker3D, "anchor %s is a Marker3D" % a)
	s.queue_free()


func test_anchor_positions() -> void:
	var s: Node3D = _make()
	var chest: Node3D = s.get_node("NumberChest") as Node3D
	var l: Node3D = s.get_node("NumberShoulderL") as Node3D
	var r: Node3D = s.get_node("NumberShoulderR") as Node3D
	var back: Node3D = s.get_node("NumberHelmetBack") as Node3D
	expect(l.position.x < 0.0 and r.position.x > 0.0, "shoulder anchors are on the left and right")
	expect(chest.position.z > 0.0 and back.position.z < 0.0, "chest faces front, helmet number sits behind")
	expect(back.position.y > chest.position.y, "the helmet's number is above the chest's")
	expect(chest.global_transform.basis.z.z > 0.9, "the chest number faces +Z")
	expect(back.global_transform.basis.z.z < -0.9, "the helmet number faces -Z")
	s.queue_free()


func test_stands_about_two_metres_ten() -> void:
	var s: Node3D = _make()
	var b: AABB = _bounds(s)
	expect(absf(b.end.y - 2.1) < 0.06, "helmet top near 2.1 m, got %.3f" % b.end.y)
	expect(absf(b.position.y) < 0.02, "the boots stand on Y=0, got %.3f" % b.position.y)
	expect(absf(b.get_center().x) < 0.03, "centred on X, got %.3f" % b.get_center().x)
	expect(b.size.x > 1.0 and b.size.x < 1.4, "about 1.2 m across the arms, got %.3f" % b.size.x)
	s.queue_free()


func test_band_surface() -> void:
	var s: Node3D = _make()
	var limbs: MeshInstance3D = _first_mesh(s.get_node("Body"))
	expect(limbs != null, "the suit GLB has a mesh")
	var found: bool = false
	if limbs != null:
		for i: int in limbs.mesh.get_surface_count():
			var m: Material = limbs.mesh.surface_get_material(i)
			if m != null and "crew_band_1" in m.resource_name:
				found = true
				var bb: AABB = limbs.mesh.get_aabb()
				expect(bb.size.y > 1.5, "the suit spans its height")
	expect(found, "the upper-arm bands have their own crew_band_1 surface")
	s.queue_free()


func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n as MeshInstance3D
	for c: Node in n.get_children():
		var r: MeshInstance3D = _first_mesh(c)
		if r != null:
			return r
	return null


const BONES: Array[String] = [
	"root", "hips", "spine", "chest", "neck", "head", "backpack",
	"shoulder_L", "upper_arm_L", "forearm_L", "hand_L", "thigh_L", "shin_L", "foot_L",
	"shoulder_R", "upper_arm_R", "forearm_R", "hand_R", "thigh_R", "shin_R", "foot_R",
]


func _skeleton(s: Node3D) -> Skeleton3D:
	var found: Array[Node] = s.find_children("*", "Skeleton3D", true, false)
	return null if found.is_empty() else found[0] as Skeleton3D


func test_skeleton_has_the_crew_bones() -> void:
	var s: Node3D = _make()
	var skel: Skeleton3D = _skeleton(s)
	expect(skel != null, "the suit has a Skeleton3D")
	if skel != null:
		for b: String in BONES:
			expect(skel.find_bone(b) >= 0, "bone %s exists" % b)
		expect(skel.get_bone_parent(skel.find_bone("forearm_L")) == skel.find_bone("upper_arm_L"), "the forearm hangs from the upper arm")
	s.queue_free()


## Every vertex of the mesh at rest and with `bone` rotated 40 degrees: {"rest", "posed" (Vector3 per vertex) and "bones" (the skeleton bones with weight, per vertex)}.
func _skin_pass(skel: Skeleton3D, mi: MeshInstance3D, bone: String) -> Dictionary:
	var rest: PackedVector3Array = PackedVector3Array()
	var posed: PackedVector3Array = PackedVector3Array()
	var used: Array[Array] = []
	var skin: Skin = mi.skin
	for pass_i: int in 2:
		if pass_i == 1:
			skel.set_bone_pose_rotation(skel.find_bone(bone), Quaternion(Vector3.RIGHT, deg_to_rad(40.0)))
		for si: int in mi.mesh.get_surface_count():
			var arr: Array = mi.mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
			for v: int in verts.size():
				var p: Vector3 = Vector3.ZERO
				var set_v: Array = []
				for k: int in 4:
					var w: float = weights[v * 4 + k]
					if w <= 0.0:
						continue
					var bi: int = bones[v * 4 + k]
					var sb: int = skin.get_bind_bone(bi)
					if sb < 0:
						sb = skel.find_bone(skin.get_bind_name(bi))
					p += w * ((skel.get_bone_global_pose(sb) * skin.get_bind_pose(bi)) * verts[v])
					set_v.append(sb)
				if pass_i == 0:
					rest.append(p)
					used.append(set_v)
				else:
					posed.append(p)
	return {"rest": rest, "posed": posed, "bones": used}


func test_rotating_a_bone_moves_only_its_segments() -> void:
	var s: Node3D = _make()
	var skel: Skeleton3D = _skeleton(s)
	var mi: MeshInstance3D = _first_mesh(s)
	expect(skel != null and mi != null and mi.skin != null, "a skinned mesh under a skeleton")
	if skel == null or mi == null or mi.skin == null:
		s.queue_free()
		return
	var arm: int = skel.find_bone("upper_arm_L")
	var r: Dictionary = _skin_pass(skel, mi, "upper_arm_L")
	var rest: PackedVector3Array = r["rest"]
	var posed: PackedVector3Array = r["posed"]
	var used: Array = r["bones"]
	var family: Array[int] = [arm, skel.find_bone("forearm_L"), skel.find_bone("hand_L")]
	var moved: int = 0
	var unbound: int = 0
	var head_moved: int = 0
	var other_arm_moved: int = 0
	for v: int in rest.size():
		if rest[v].distance_to(posed[v]) <= 0.0005:
			continue
		moved += 1
		var follows: bool = false
		for b: int in used[v]:
			if family.has(b):
				follows = true
		if not follows:
			unbound += 1
		if rest[v].y > 1.7:
			head_moved += 1
		if rest[v].x > 0.0:
			other_arm_moved += 1
	expect(moved > 100, "rotating the upper arm moves its segments (%d vertices moved)" % moved)
	expect(unbound == 0, "a vertex moves only if it is bound to the rotated bone or its children (%d were not)" % unbound)
	expect(head_moved == 0, "the helmet does not follow the arm (%d vertices)" % head_moved)
	expect(other_arm_moved == 0, "the right side does not follow the left arm (%d vertices)" % other_arm_moved)
	s.queue_free()
