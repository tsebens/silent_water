extends TestCase
## The scout's hull shell (M29.4, #2097): a static scene of one GLB, sized to the program's envelope, with the seats' interface
## frames in its catalogue entry and no script.

const SCENE: String = "res://assets/models/vehicles/scout_hull_shell/scout_hull_shell.tscn"
const ENTRY: String = "res://assets/models/vehicles/scout_hull_shell/component.yaml"
const SEATS: Array[String] = ["dome_ring", "roof_insert", "module_plate", "pod_port", "pod_starboard", "stern_duct"]


func _aabb_of(node: Node) -> AABB:
	var out: AABB = AABB()
	var first: bool = true
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi: MeshInstance3D = n as MeshInstance3D
			var box: AABB = mi.global_transform * mi.mesh.get_aabb()
			out = box if first else out.merge(box)
			first = false
		stack.append_array(n.get_children())
	return out


func _load() -> Node3D:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	return root


func _triangles(node: Node) -> int:
	var total: int = 0
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mesh: Mesh = (n as MeshInstance3D).mesh
			for s: int in mesh.get_surface_count():
				total += mesh.surface_get_array_len(s) / 3 if mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] == null else (mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		stack.append_array(n.get_children())
	return total


func test_envelope_matches_the_program() -> void:
	var root: Node3D = _load()
	var box: AABB = _aabb_of(root)
	expect(box.size.z >= 6.8 and box.size.z <= 8.5, "the shell alone is 6.8 to 8.5 m long: the dome and duct complete the 8 m (%.2f)" % box.size.z)
	expect(box.size.x >= 3.3 and box.size.x <= 3.7, "width 3.3 to 3.7 m (%.2f)" % box.size.x)
	expect(box.size.y >= 4.4 and box.size.y <= 4.8, "belly to top about 4.6 m, as the program says (%.2f)" % box.size.y)
	expect(absf(box.end.y - 2.5) < 0.1, "level top line at y 2.5 (%.2f)" % box.end.y)
	expect(absf(box.position.y + 2.1) < 0.1, "belly bottom at y -2.1 (%.2f)" % box.position.y)
	root.queue_free()


func test_shell_is_within_its_triangle_budget() -> void:
	var root: Node3D = _load()
	var n: int = _triangles(root)
	expect(n > 0 and n <= 10000, "at most 10,000 triangles (%d)" % n)
	root.queue_free()


func test_scene_has_no_script_and_one_mesh_with_three_surfaces() -> void:
	var root: Node3D = _load()
	expect(root.get_script() == null, "no script on the root")
	var found: int = 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		expect(n.get_script() == null, "no script on %s" % n.name)
		if n is MeshInstance3D:
			found += 1
			expect((n as MeshInstance3D).mesh.get_surface_count() == 3, "hull, bands and hatch seam are three surfaces")
		stack.append_array(n.get_children())
	expect(found == 1, "one mesh (%d)" % found)
	root.queue_free()


func test_entry_records_every_seat_frame() -> void:
	var text: String = FileAccess.get_file_as_string(ENTRY)
	for s: String in SEATS:
		expect(text.contains("  %s:" % s), "the entry records seat %s" % s)
	expect(text.contains("belly_hatch:"), "the entry records the belly hatch")
	var scout: String = FileAccess.get_file_as_string("res://assets/models/vehicles/scout/program.yaml")
	expect(scout.contains("pod_port: [-1.6, 0.1, 0.9]") and text.contains("-1.6"), "pod frames come from the program")


func test_entry_records_the_seams_and_a_bounded_well_count() -> void:
	var text: String = FileAccess.get_file_as_string(ENTRY)
	expect(text.contains("seams:") and text.contains("wells:"), "the entry records its seams and wells")
	for s: String in ["dome_collar", "roof_edge", "belly_line", "centreline", "side_bay", "tail_break"]:
		expect(text.contains("    - %s" % s) or text.contains("%s" % s), "the entry names the %s seam" % s)
	var n: int = 0
	for line: String in text.split("\n"):
		if line.strip_edges().begins_with("well_count:"):
			n = line.split(":")[1].strip_edges().to_int()
	expect(n > 0 and n <= 150, "wells are counted and at most 150 (%d)" % n)


func test_seams_and_wells_add_surface_without_blowing_the_budget() -> void:
	var root: Node3D = _load()
	var n: int = _triangles(root)
	expect(n > 3500, "the seams and wells add triangles over the bare shell (%d)" % n)
	expect(n <= 9000, "and leave room under the 10,000 budget for the components (%d)" % n)
	root.queue_free()
