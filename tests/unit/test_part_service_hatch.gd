extends TestCase
## The service hatch facility part: a static scene with its lamp bar in its own node and a Centre anchor.

const PATH: String = "res://assets/models/facility_parts/service_hatch/service_hatch.tscn"
const TRIANGLE_BUDGET: int = 2000


func _make() -> Node3D:
	var n: Node3D = (load(PATH) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _triangles(root: Node) -> int:
	var total: int = 0
	for m: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (m as MeshInstance3D).mesh
		for s: int in mesh.get_surface_count():
			total += (mesh.surface_get_array_len(s) if mesh.surface_get_array_index_len(s) == 0 else mesh.surface_get_array_index_len(s)) / 3
	return total


func test_scene_loads_with_a_separate_lamp_bar() -> void:
	var n: Node3D = _make()
	expect(n != null, "scene loads")
	expect(n.get_node_or_null("LampBar") != null, "the lamp bar is its own node")
	expect(n.get_node_or_null("Body") != null, "the body is its own node")
	expect(n.get_script() == null, "no script")
	n.queue_free()


func test_centre_anchor_is_at_the_hatch_centre() -> void:
	var n: Node3D = _make()
	var c: Node3D = n.get_node_or_null("Centre") as Node3D
	expect(c != null, "Centre anchor exists")
	if c != null:
		expect(c.position.is_equal_approx(Vector3(0.0, 0.4, 0.0)), "Centre at (0, 0.4, 0): %s" % c.position)
	n.queue_free()


func test_frame_is_grounded_centred_and_faces_plus_z() -> void:
	var n: Node3D = _make()
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	expect(absf(box.position.y) < 0.001, "grounded at Y=0: %s" % box)
	expect(absf(box.end.z) < 0.001, "outer face at Z=0: %s" % box)
	expect(absf(box.size.x - 1.0) < 0.001 and absf(box.size.y - 0.8) < 0.001, "1.0 x 0.8 m: %s" % box)
	expect(absf(box.position.x + box.end.x) < 0.001, "centred on X: %s" % box)
	n.queue_free()


func test_triangles_are_under_budget() -> void:
	var n: Node3D = _make()
	var t: int = _triangles(n)
	expect(t > 0 and t <= TRIANGLE_BUDGET, "%d triangles, budget %d" % [t, TRIANGLE_BUDGET])
	n.queue_free()
