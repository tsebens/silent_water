extends TestCase
## The cable gland facility part: three sizes, each 1 m tall, flange radius per size, and a stub leaving low and level
## along +Z with the Cable anchor at its tip (#2309).

const DIR: String = "res://assets/models/facility_parts/cable_gland/cable_gland_%s.tscn"
const RADII: Dictionary = {"field": 0.57, "trunk": 0.78, "hub": 1.43}
const TRIANGLE_BUDGET: int = 1000


func _make(size: String) -> Node3D:
	var n: Node3D = (load(DIR % size) as PackedScene).instantiate() as Node3D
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


func test_three_sizes_load_with_the_cable_anchor() -> void:
	for size: String in RADII:
		var n: Node3D = _make(size)
		expect(n != null, "%s loads" % size)
		expect(n.get_script() == null, "%s has no script" % size)
		var a: Node3D = n.get_node_or_null("Cable") as Node3D
		expect(a != null, "%s has a Cable anchor" % size)
		if a != null:
			expect(absf(a.position.x) < 0.001, "%s Cable on the centre line: %s" % [size, a.position])
			expect(a.position.z > RADII[size], "%s Cable past the flange along +Z: %s" % [size, a.position])
			expect(a.position.y > 0.12 and a.position.y < 0.5, "%s Cable low, above the flange: %s" % [size, a.position])
			expect(a.basis.is_equal_approx(Basis.IDENTITY), "%s Cable leaves along +Z" % size)
		n.queue_free()


func test_each_size_has_its_radius_and_is_1m_tall() -> void:
	for size: String in RADII:
		var n: Node3D = _make(size)
		var box: AABB = _bounds(n)
		var r: float = RADII[size]
		expect(absf(box.size.x * 0.5 - r) < 0.02 and absf(box.position.z + r) < 0.02, "%s radius %.2f: %s" % [size, r, box])
		var tip: Node3D = n.get_node(^"Cable") as Node3D
		expect(absf(box.end.z - tip.position.z) < 0.002, "%s reaches out to its stub tip along +Z: %s" % [size, box])
		expect(absf(box.position.y) < 0.001 and absf(box.end.y - 1.0) < 0.001, "%s grounded and 1.0 m tall: %s" % [size, box])
		n.queue_free()


func test_triangles_are_under_budget() -> void:
	for size: String in RADII:
		var n: Node3D = _make(size)
		var t: int = _triangles(n)
		expect(t > 0 and t < TRIANGLE_BUDGET, "%s: %d triangles, budget under %d" % [size, t, TRIANGLE_BUDGET])
		n.queue_free()


func test_each_stub_is_as_wide_as_its_gauge() -> void:
	var gauges: Dictionary = {"field": 1, "trunk": 2, "hub": 3}
	for size: String in gauges:
		var n: Node3D = _make(size)
		var want: float = CableGauges.diameter_for(gauges[size])
		var width: float = -1.0
		for m: Node in n.find_children("*", "MeshInstance3D", true, false):
			var mesh: Mesh = (m as MeshInstance3D).mesh
			for sf: int in mesh.get_surface_count():
				var verts: PackedVector3Array = mesh.surface_get_arrays(sf)[Mesh.ARRAY_VERTEX] as PackedVector3Array
				var lo: Vector3 = verts[0]
				var hi: Vector3 = verts[0]
				for v: Vector3 in verts:
					lo = lo.min(v)
					hi = hi.max(v)
				# The stub is the surface that reaches out to the Cable tip along +Z.
				var tip: float = (n.get_node(^"Cable") as Node3D).position.z
				if absf(hi.z - tip) < 0.001:
					width = maxf(hi.x - lo.x, hi.y - lo.y)
		expect(width > 0.0, "%s has a stub surface reaching its tip" % size)
		expect(absf(width - want) < 0.002, "%s stub %.3f m wide, gauge %d table diameter %.3f m" % [size, width, gauges[size], want])
		n.queue_free()
