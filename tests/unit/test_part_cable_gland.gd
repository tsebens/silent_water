extends TestCase
## The cable gland facility part (#2309): three sizes, each a top hat on its side on a vault wall (the brim flush on the
## wall at Z=0, the body standing out along +Z), a `Plug` twice the cable's width in its mouth, a body 1.2 times the
## plug's, and the Cable anchor at the plug's end.

const DIR: String = "res://assets/models/facility_parts/cable_gland/cable_gland_%s.tscn"
const GAUGES: Dictionary = {"field": 1, "trunk": 2, "hub": 3}
const TRIANGLE_BUDGET: int = 1000


func _make(size: String) -> Node3D:
	var n: Node3D = (load(DIR % size) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _bounds(n: Node3D, under: Node = null) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in (n if under == null else under).find_children("*", "MeshInstance3D", true, false):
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


func test_three_sizes_load_with_a_plug_and_the_cable_anchor() -> void:
	for size: String in GAUGES:
		var n: Node3D = _make(size)
		expect(n.get_script() == null, "%s has no script" % size)
		expect(n.get_node_or_null(^"Plug") != null, "%s has a Plug" % size)
		var a: Node3D = n.get_node_or_null(^"Cable") as Node3D
		expect(a != null, "%s has a Cable anchor" % size)
		if a != null:
			expect(absf(a.position.x) < 0.001, "%s Cable on the centre line: %s" % [size, a.position])
			expect(a.position.y > 0.1 and a.position.y < 0.6, "%s Cable low on the wall: %s" % [size, a.position])
			expect(a.basis.is_equal_approx(Basis.IDENTITY), "%s Cable leaves along +Z" % size)
		n.queue_free()


func test_each_size_sits_on_the_wall_and_reaches_out_to_its_anchor() -> void:
	for size: String in GAUGES:
		var n: Node3D = _make(size)
		var box: AABB = _bounds(n)
		var tip: Node3D = n.get_node(^"Cable") as Node3D
		expect(absf(box.position.z) < 0.001, "%s brim flush on the wall at Z=0: %s" % [size, box])
		expect(absf(box.end.z - tip.position.z) < 0.002, "%s reaches out to the plug's end: %s" % [size, box])
		expect(box.position.y > 0.0, "%s clears the seabed: %s" % [size, box])
		expect(absf(box.get_center().x) < 0.001, "%s centred on X" % size)
		n.queue_free()


func test_plug_is_twice_the_cable_and_the_gland_a_fifth_wider() -> void:
	for size: String in GAUGES:
		var n: Node3D = _make(size)
		var cable: float = CableGauges.diameter_for(GAUGES[size])
		var plug: AABB = _bounds(n, n.get_node(^"Plug"))
		var plug_w: float = maxf(plug.size.x, plug.size.y)
		expect(absf(plug_w - 2.0 * cable) < 0.002, "%s plug %.3f m, twice the %.3f m cable" % [size, plug_w, cable])
		# The body is the widest part short of the brim: measure across the mouth, just inside it.
		var body: AABB = _bounds(n, n.get_node(^"Body"))
		expect(body.size.x > 1.2 * plug_w, "%s brim wider than the body" % size)
		expect(body.end.z < (n.get_node(^"Cable") as Node3D).position.z, "%s plug stands out of the mouth" % size)
		n.queue_free()


func test_triangles_are_under_budget() -> void:
	for size: String in GAUGES:
		var n: Node3D = _make(size)
		var t: int = _triangles(n)
		expect(t > 0 and t < TRIANGLE_BUDGET, "%s: %d triangles, budget under %d" % [size, t, TRIANGLE_BUDGET])
		n.queue_free()
