extends TestCase
## The generated field junction (docs/asset_process.md 10.6, concept #1263): the scene loads, every named anchor is where
## the program puts it, the nine route markers are instances (two dead-red), and the whole stays inside the program's pad
## (assets/models/facilities/field_junction/renders/report.txt: x -8..8, z -6..7) and the triangle budget.

const SCENE: String = "res://assets/models/facilities/field_junction/field_junction.tscn"
const AMBER: String = "res://assets/models/facility_parts/route_marker/route_marker_amber.tscn"
const RED: String = "res://assets/models/facility_parts/route_marker/route_marker_red.tscn"
const GLAND: String = "res://assets/models/facility_parts/cable_gland/cable_gland_field.tscn"
const HATCH: String = "res://assets/models/facility_parts/service_hatch/service_hatch.tscn"
const READOUT: String = "res://assets/models/facility_parts/readout_housing/readout_housing_field.tscn"
const MAST: String = "res://assets/models/facility_parts/marker_mast/marker_mast_field.tscn"
const PAD_X: Vector2 = Vector2(-8.0, 8.0)
const PAD_Z: Vector2 = Vector2(-6.0, 7.0)
const TRIANGLE_BUDGET: int = 60000
const TOL_M: float = 0.1
const DEAD: Array[String] = ["marker_out_e_2", "marker_out_e_3"]


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _markers(j: Node3D) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c: Node in j.get_children():
		if c is Marker3D and c.name.begins_with("marker_"):
			out.append(c as Node3D)
	return out


func _instances(j: Node, path: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c: Node in j.find_children("*", "Node3D", true, false):
		if (c as Node3D).scene_file_path == path:
			out.append(c as Node3D)
	return out


func test_scene_loads_without_a_script() -> void:
	var j: Node3D = _make()
	expect(j != null and j.get_script() == null, "the field junction loads and its root carries no script")


func test_anchors_sit_where_the_program_puts_them() -> void:
	var j: Node3D = _make()
	var want: Dictionary = {
		"breaker_bay": Vector3(0.0, 0.9, -1.5),
		"readout": Vector3(-1.2, 1.1, -1.5),
		"lead_socket": Vector3(2.0, 0.9, -0.95),
		"sub_hover": Vector3(0.0, 2.0, -14.0),
		"marker_feed_in_1": Vector3(-5.9, 0.0, 26.04),
		"marker_out_e_3": Vector3(67.55, 0.0, 37.21),
	}
	for a: String in want:
		var n: Node3D = j.get_node_or_null(a) as Node3D
		expect(n is Marker3D, "anchor %s is a Marker3D" % a)
		if n == null:
			continue
		expect(n.position.distance_to(want[a]) <= TOL_M, "%s at %s (program %s)" % [a, n.position, want[a]])
	var v: Node3D = j.get_node("vault") as Node3D
	expect(absf(v.position.x) <= TOL_M and absf(v.position.z) <= TOL_M and absf(v.position.y - 1.4) <= TOL_M, "vault anchor is the roof's centre (%s)" % v.position)


func test_front_anchors_face_the_front() -> void:
	var j: Node3D = _make()
	for a: String in ["breaker_bay", "readout"]:
		expect((j.get_node(a) as Node3D).global_transform.basis.z.z < -0.99, "%s faces -Z, the front" % a)
	expect((j.get_node("lead_socket") as Node3D).global_transform.basis.z.x > 0.99, "lead_socket faces +X, the east side")


func test_nine_markers_two_dead() -> void:
	var j: Node3D = _make()
	var ms: Array[Node3D] = _markers(j)
	expect(ms.size() == 9, "nine marker anchors (found %d)" % ms.size())
	expect(_instances(j, AMBER).size() == 7 and _instances(j, RED).size() == 2, "seven amber and two red route_marker instances")
	for m: Node3D in ms:
		var dead: bool = String(m.name) in DEAD
		var want: String = RED if dead else AMBER
		expect(_instances(m, want).size() == 1, "%s carries one %s marker" % [m.name, "dead" if dead else "live"])


func test_parts_are_instanced() -> void:
	var j: Node3D = _make()
	expect(_instances(j, GLAND).size() == 3, "three field cable glands")
	expect(_instances(j.get_node("breaker_bay"), HATCH).size() == 1, "the service hatch is at the breaker bay")
	expect(_instances(j.get_node("readout"), READOUT).size() == 1, "the readout housing is at the readout")
	expect(_instances(j, MAST).size() == 1, "the marker mast")


func _mesh_bounds(j: Node3D, skip: Array[String]) -> AABB:
	var out: AABB = AABB()
	var first: bool = true
	for n: Node in j.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh == null:
			continue
		var top: Node = mi
		while top.get_parent() != j:
			top = top.get_parent()
		if String(top.name) in skip:
			continue
		var b: AABB = j.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


func test_exterior_inside_the_pad() -> void:
	var j: Node3D = _make()
	var skip: Array[String] = ["Cables"]
	for m: Node3D in _markers(j):
		skip.append(String(m.name))
	var b: AABB = _mesh_bounds(j, skip)
	expect(b.position.x >= PAD_X.x and b.end.x <= PAD_X.y, "x %.1f..%.1f inside the pad %s" % [b.position.x, b.end.x, PAD_X])
	expect(b.position.z >= PAD_Z.x and b.end.z <= PAD_Z.y, "z %.1f..%.1f inside the pad %s" % [b.position.z, b.end.z, PAD_Z])
	expect(b.position.y > -0.85 and b.end.y < 5.0, "from the sunk vault to the mast (%.2f..%.2f m)" % [b.position.y, b.end.y])


func test_triangles_within_budget() -> void:
	var j: Node3D = _make()
	var tris: int = 0
	for n: Node in j.find_children("*", "MeshInstance3D", true, false):
		var m: Mesh = (n as MeshInstance3D).mesh
		if m == null:
			continue
		for s: int in range(m.get_surface_count()):
			var arr: Array = m.surface_get_arrays(s)
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			tris += (idx as PackedInt32Array).size() / 3 if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	expect(tris > 0 and tris <= TRIANGLE_BUDGET, "%d triangles inside the %d budget (parts included)" % [tris, TRIANGLE_BUDGET])
