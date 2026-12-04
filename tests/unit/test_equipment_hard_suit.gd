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
	var limbs: MeshInstance3D = _first_mesh(s.get_node("Limbs"))
	expect(limbs != null, "the limbs GLB has a mesh")
	var found: bool = false
	if limbs != null:
		for i: int in limbs.mesh.get_surface_count():
			var m: Material = limbs.mesh.surface_get_material(i)
			if m != null and "crew_band_1" in m.resource_name:
				found = true
				var bb: AABB = limbs.mesh.get_aabb()
				expect(bb.size.y > 1.5, "the limbs span the suit's height")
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
