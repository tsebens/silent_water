extends TestCase
## The readout housing facility part: a static recessed display plate in a bezel, in a `field` and a `standard` size.

const DIR: String = "res://assets/models/facility_parts/readout_housing/"
const SIZES: Dictionary = {"field": Vector2(0.45, 0.3), "standard": Vector2(0.5, 0.35)}
const TRIANGLE_BUDGET: int = 1000


func _make(size: String) -> Node3D:
	var n: Node3D = (load(DIR + "readout_housing_%s.tscn" % size) as PackedScene).instantiate() as Node3D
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


func test_both_sizes_load_with_a_readout_anchor() -> void:
	for size: String in SIZES:
		var n: Node3D = _make(size)
		expect(n != null, "%s loads" % size)
		expect(n.get_script() == null, "%s has no script" % size)
		var a: Marker3D = n.get_node_or_null("readout") as Marker3D
		expect(a != null, "%s has a readout Marker3D" % size)
		if a != null:
			expect(absf(a.position.x) < 0.001 and absf(a.position.y) < 0.001, "%s anchor on the face centre: %s" % [size, a.position])
		n.queue_free()


func test_face_size_and_anchor_depth() -> void:
	for size: String in SIZES:
		var n: Node3D = _make(size)
		var face: Node3D = n.get_node("Face") as Node3D
		var box: AABB = _bounds(face)
		var want: Vector2 = SIZES[size]
		expect(absf(box.size.x - want.x) < 0.02 and absf(box.size.y - want.y) < 0.02, "%s face %s, want %s" % [size, box.size, want])
		var a: Marker3D = n.get_node("readout") as Marker3D
		expect(absf(a.position.z - (box.end.z + 0.002)) < 0.0005, "%s anchor 2 mm proud of the face: %s vs %s" % [size, a.position.z, box.end.z])
		expect(_bounds(n).end.z < 0.001, "%s nothing stands in front of the bezel plane" % size)
		n.queue_free()


func test_triangles_are_under_budget() -> void:
	for size: String in SIZES:
		var n: Node3D = _make(size)
		var t: int = _triangles(n)
		expect(t > 0 and t <= TRIANGLE_BUDGET, "%s: %d triangles, budget %d" % [size, t, TRIANGLE_BUDGET])
		n.queue_free()
