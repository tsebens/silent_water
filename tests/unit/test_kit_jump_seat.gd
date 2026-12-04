extends TestCase
## The generated jump seat (docs/asset_process.md): loads, has its hinge pivot and a seat anchor,
## and stays inside the furniture triangle budget.

const SCENE: String = "res://assets/models/furniture/jump_seat/jump_seat.tscn"
const BUDGET: int = 3000


func _tris(root: Node) -> int:
	var n: int = 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			var mesh: Mesh = (node as MeshInstance3D).mesh
			for s: int in mesh.get_surface_count():
				var arrays: Array = mesh.surface_get_arrays(s)
				var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				n += (idx.size() if idx.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		stack.append_array(node.get_children())
	return n


func test_loads_with_hinge_and_seat_anchor() -> void:
	var seat: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	expect(seat != null, "scene loads")
	expect(seat.get_node_or_null("SeatHinge") is Node3D, "has the SeatHinge pivot")
	var sit: Node3D = seat.get_node_or_null("SitPoint") as Node3D
	expect(sit != null, "has a SitPoint")
	if sit != null:
		expect(absf(sit.position.y - 0.45) < 0.05, "seat anchor at seat height (y %.3f)" % sit.position.y)
		expect(sit.position.z < 0.0, "seat stands out toward -Z from the bulkhead")
	seat.free()


func test_within_furniture_triangle_budget() -> void:
	var seat: Node = (load(SCENE) as PackedScene).instantiate()
	var t: int = _tris(seat)
	expect(t > 0 and t <= BUDGET, "%d triangles within %d" % [t, BUDGET])
	seat.free()


func test_pad_folds_with_the_hinge() -> void:
	var seat: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	var hinge: Node3D = seat.get_node_or_null("SeatHinge") as Node3D
	expect(hinge != null and hinge.get_node_or_null("Pad") != null, "the pad hangs under SeatHinge")
	expect(seat.get_node_or_null("Model/Pad") == null, "the pad is not part of the fixed model")
	seat.free()
