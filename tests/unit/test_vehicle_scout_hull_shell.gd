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
	expect(box.size.z >= 7.5 and box.size.z <= 8.5, "length 7.5 to 8.5 m (%.2f)" % box.size.z)
	expect(box.size.x >= 2.7 and box.size.x <= 3.3, "width 2.7 to 3.3 m (%.2f)" % box.size.x)
	expect(box.size.y >= 4.4 and box.size.y <= 4.8, "belly to top about 4.6 m, as the program says (%.2f)" % box.size.y)
	expect(absf(box.end.y - 2.5) < 0.1, "level top line at y 2.5 (%.2f)" % box.end.y)
	expect(absf(box.position.y + 2.1) < 0.1, "belly bottom at y -2.1 (%.2f)" % box.position.y)
	root.queue_free()


func test_shell_is_within_its_pro_forma_triangle_budget() -> void:
	var root: Node3D = _load()
	var n: int = _triangles(root)
	expect(n > 0 and n <= 500000, "at most the pro-forma 500,000 triangles (%d)" % n)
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
	expect(scout.contains("pod_port: [-1.55, -1.4, 1.2]") and text.contains("-1.55"), "pod frames come from the program")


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


func test_smooth_skin_is_finely_tessellated() -> void:
	var root: Node3D = _load()
	var n: int = _triangles(root)
	expect(n > 100000, "fine tessellation reads smooth in the close three-quarter view (%d triangles)" % n)
	expect(n <= 500000, "and stays inside the pro-forma budget (%d)" % n)
	root.queue_free()


## Seat frames of the previous entry (7,024-triangle build, M29.5): the smooth-skin rebuild changes none of them.
const PREVIOUS_SEATS: Dictionary = {
	"dome_ring": [Vector3(0.0, -0.45, -2.9), Vector3(0, 0, -1)],
	"roof_insert": [Vector3(0.0, 2.5, -0.3), Vector3(0, 1, 0)],
	"module_plate": [Vector3(1.5, 0.9, -1.8), Vector3(1, 0, 0)],
	"pod_port": [Vector3(-1.55, -1.4, 1.2), Vector3(-1, 0, 0)],
	"pod_starboard": [Vector3(1.55, -1.4, 1.2), Vector3(1, 0, 0)],
	"stern_duct": [Vector3(0.0, 1.1, 4.0), Vector3(0, 0, 1)],
}


func test_seats_are_unchanged_from_the_previous_entry() -> void:
	var entry: Dictionary = _parse_seats(FileAccess.get_file_as_string(ENTRY))
	for seat: String in PREVIOUS_SEATS:
		var want: Array = PREVIOUS_SEATS[seat]
		expect(entry.has(seat), "the entry records seat %s" % seat)
		if not entry.has(seat):
			continue
		var pos: Vector3 = entry[seat]["position_m"]
		var axis: Vector3 = entry[seat]["axis"]
		expect(pos.is_equal_approx(want[0]), "seat %s position unchanged (%s)" % [seat, pos])
		expect(axis.is_equal_approx(want[1]), "seat %s axis unchanged (%s)" % [seat, axis])


func test_entry_records_the_budget() -> void:
	var text: String = FileAccess.get_file_as_string(ENTRY)
	expect(text.contains("triangle_budget: 500000"), "the entry records the pro-forma budget")


## Reads `seats:` of the entry: `  name:` then `position_m:` and `axis:` lists of three numbers.
func _parse_seats(text: String) -> Dictionary:
	var out: Dictionary = {}
	var seat: String = ""
	var key: String = ""
	var vals: Array[float] = []
	var in_seats: bool = false
	for raw: String in text.split("\n"):
		if not raw.begins_with(" ") and raw.strip_edges() != "":
			in_seats = raw.begins_with("seats:")
			continue
		if not in_seats:
			continue
		var line: String = raw.strip_edges()
		if raw.begins_with("  ") and not raw.begins_with("   ") and line.ends_with(":"):
			seat = line.trim_suffix(":")
			out[seat] = {}
		elif line == "position_m:" or line == "axis:":
			key = line.trim_suffix(":")
			vals = []
		elif line.begins_with("- ") and key != "":
			vals.append(line.substr(2).to_float())
			if vals.size() == 3:
				out[seat][key] = Vector3(vals[0], vals[1], vals[2])
				key = ""
	return out
