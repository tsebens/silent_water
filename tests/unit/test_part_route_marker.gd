extends TestCase
## The route marker facility part: a static 1.3 m post with a `Lamp` node, in an amber (live) and a red (dead) variant.

const DIR: String = "res://assets/models/facility_parts/route_marker/"
const VARIANTS: Array[String] = ["route_marker_amber.tscn", "route_marker_red.tscn"]
const TRIANGLE_BUDGET: int = 500


func _make(file: String) -> Node3D:
	var n: Node3D = (load(DIR + file) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _bounds(n: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _triangles(root: Node) -> int:
	var total: int = 0
	for m: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (m as MeshInstance3D).mesh
		for s: int in mesh.get_surface_count():
			total += (mesh.surface_get_array_len(s) if mesh.surface_get_array_index_len(s) == 0 else mesh.surface_get_array_index_len(s)) / 3
	return total


func test_both_variants_load_with_a_lamp_node() -> void:
	for f: String in VARIANTS:
		var n: Node3D = _make(f)
		expect(n != null, "%s loads" % f)
		expect(n.get_script() == null, "%s has no script" % f)
		expect(n.get_node_or_null("Lamp") != null, "%s has a Lamp node" % f)
		n.queue_free()


func test_post_is_grounded_1_3m_tall_and_0_25m_wide() -> void:
	for f: String in VARIANTS:
		var n: Node3D = _make(f)
		var box: AABB = _bounds(n)
		expect(absf(box.position.y) < 0.001, "%s grounded at Y=0: %s" % [f, box])
		expect(absf(box.end.y - 1.3) < 0.02, "%s 1.3 m tall: %s" % [f, box])
		expect(absf(box.size.x * 0.5 - 0.25) < 0.02, "%s radius 0.25 m: %s" % [f, box])
		n.queue_free()


func test_triangles_are_under_budget() -> void:
	for f: String in VARIANTS:
		var n: Node3D = _make(f)
		var t: int = _triangles(n)
		expect(t > 0 and t < TRIANGLE_BUDGET, "%s: %d triangles, budget %d" % [f, t, TRIANGLE_BUDGET])
		n.queue_free()
