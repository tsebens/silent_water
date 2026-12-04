extends TestCase
## The hard suit's upper body: the scene loads, stands about 2.1 m tall, and carries the four crew-number anchors.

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
	expect(b.position.y > 0.6, "the upper body ends above the knees")
	s.queue_free()
