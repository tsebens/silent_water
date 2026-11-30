extends TestCase
## The marker mast facility part: a static scene per site height with a `Strobe` node at the top.

const DIR: String = "res://assets/models/facility_parts/marker_mast/"
const HEIGHTS: Dictionary = {"marker_mast_field.tscn": 3.5, "marker_mast_trunk.tscn": 6.1, "marker_mast_hub.tscn": 6.0}
const TRIANGLE_BUDGET: int = 800


func _make(file: String) -> Node3D:
	var n: Node3D = (load(DIR + file) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _bounds(n: Node) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	var root: Node3D = n as Node3D
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = root.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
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


func test_each_height_loads_static_with_a_strobe_node() -> void:
	for f: String in HEIGHTS:
		var n: Node3D = _make(f)
		expect(n != null, "%s loads" % f)
		expect(n.get_script() == null, "%s has no script" % f)
		expect(n.get_node_or_null("Strobe") != null, "%s has a Strobe node" % f)
		n.queue_free()


func test_heights_and_strobe_head() -> void:
	for f: String in HEIGHTS:
		var n: Node3D = _make(f)
		var box: AABB = _bounds(n)
		expect(absf(box.position.y) < 0.001, "%s grounded at Y=0: %s" % [f, box])
		expect(absf(box.end.y - float(HEIGHTS[f])) < 0.001, "%s is %s m tall: %s" % [f, HEIGHTS[f], box])
		var head: AABB = _bounds(n.get_node("Strobe"))
		expect(absf(head.end.y - float(HEIGHTS[f])) < 0.001, "%s strobe is at the top: %s" % [f, head])
		expect(absf(head.size.y - 0.4) < 0.001, "%s strobe head 0.4 m tall: %s" % [f, head])
		expect(absf(head.size.x - 0.6) < 0.001, "%s strobe head radius 0.3 m: %s" % [f, head])
		var shaft: AABB = _bounds(n.get_node("Body"))
		expect(shaft.size.x < 0.8, "%s mast is thin: %s" % [f, shaft])
		n.queue_free()


func test_triangles_are_under_budget() -> void:
	for f: String in HEIGHTS:
		var n: Node3D = _make(f)
		var t: int = _triangles(n)
		expect(t > 0 and t < TRIANGLE_BUDGET, "%s: %d triangles, budget %d" % [f, t, TRIANGLE_BUDGET])
		n.queue_free()
