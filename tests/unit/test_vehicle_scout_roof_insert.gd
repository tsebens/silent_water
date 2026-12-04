extends TestCase
## The scout's roof insert (M29.8, #2101): a low raised collar with the roof hatch flush in it, base ring on Y=0.

const PATH: String = "res://assets/models/vehicles/scout_roof_insert/scout_roof_insert.tscn"
const PROGRAM: String = "res://assets/models/vehicles/scout/program.yaml"
const TRIANGLE_BUDGET: int = 20000


func _make() -> Node3D:
	var n: Node3D = (load(PATH) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _program_value(key: String) -> float:
	var in_hatches: bool = false
	for raw: String in FileAccess.get_file_as_string(PROGRAM).split("\n"):
		var line: String = raw.split("#")[0].rstrip(" \t\r")
		if not line.begins_with(" "):
			in_hatches = line == "hatches:"
		elif in_hatches and line.strip_edges().begins_with(key + ":"):
			return line.split(":")[1].strip_edges().to_float()
	return -1.0


func _aabb(root: Node3D, node: Node) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in node.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = root.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func test_collar_and_hatch_are_separate_nodes() -> void:
	var n: Node3D = _make()
	expect(n.get_node_or_null("Collar") != null, "the collar is its own node")
	expect(n.get_node_or_null("RoofHatch") != null, "the roof hatch is instanced")
	n.queue_free()


func test_collar_stands_no_higher_than_the_program_limit() -> void:
	var n: Node3D = _make()
	var box: AABB = _aabb(n, n.get_node("Collar"))
	var limit: float = _program_value("collar_height_m")
	expect(limit > 0.0, "program has collar_height_m")
	expect(box.end.y <= limit + 0.001, "collar top %.4f m, limit %.4f" % [box.end.y, limit])
	expect(absf(box.position.y) < 0.001, "base ring on Y=0: %s" % box)
	var d: float = _program_value("collar_diameter_m")
	expect(box.size.x <= d + 0.001 and box.size.z <= d + 0.001, "collar no wider than %.3f m: %s" % [d, box.size])
	expect(absf(box.size.x - d) < 0.02, "collar spans its diameter: %s" % box.size)
	n.queue_free()


func test_hatch_is_upside_down_with_its_leaf_flush_at_the_top() -> void:
	var n: Node3D = _make()
	var hatch: Node3D = n.get_node("RoofHatch") as Node3D
	expect(hatch.global_transform.basis.z.is_equal_approx(Vector3.DOWN), "operator side faces down: %s" % hatch.global_transform.basis.z)
	var collar_top: float = _aabb(n, n.get_node("Collar")).end.y
	var leaf: Node = hatch.get_node_or_null("Leaf/Body")
	expect(leaf != null, "the hatch's leaf is present")
	if leaf != null:
		var top: float = _aabb(n, leaf).end.y
		expect(absf(top - collar_top) < 0.01, "leaf top %.4f is flush with the collar top %.4f" % [top, collar_top])
	n.queue_free()


func test_triangles_are_under_budget() -> void:
	var n: Node3D = _make()
	var t: int = 0
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (m as MeshInstance3D).mesh
		for s: int in mesh.get_surface_count():
			t += (mesh.surface_get_array_len(s) if mesh.surface_get_array_index_len(s) == 0 else mesh.surface_get_array_index_len(s)) / 3
	expect(t > 0 and t <= TRIANGLE_BUDGET, "%d triangles, budget %d" % [t, TRIANGLE_BUDGET])
	n.queue_free()
