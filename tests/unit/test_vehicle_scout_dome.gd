extends TestCase
## The scout dome (M29.3, #2096): a static acrylic hemisphere in a steel ring, sized from the scout program, placed by
## the ring's frame, which its catalogue entry records.

const SCENE: String = "res://assets/models/vehicles/scout_dome/scout_dome.tscn"
const ENTRY: String = "res://assets/models/vehicles/scout_dome/component.yaml"
const TRIANGLE_BUDGET: int = 20000


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _mesh(n: Node3D) -> MeshInstance3D:
	var found: Array[Node] = n.find_children("*", "MeshInstance3D", true, false)
	return found[0] as MeshInstance3D if not found.is_empty() else null


func _roles(mesh: Mesh) -> Array[String]:
	var out: Array[String] = []
	for s: int in mesh.get_surface_count():
		var m: Material = mesh.surface_get_material(s)
		out.append(String(m.resource_path.get_file().get_basename()) if m != null else "")
	return out


func _entry_text() -> String:
	return FileAccess.get_file_as_string(ENTRY)


func test_loads_static_with_no_script() -> void:
	var n: Node3D = _make()
	expect(n != null and n.get_script() == null, "loads with no script")
	expect(_mesh(n) != null, "has a mesh")
	n.queue_free()


func test_bounds_are_a_hemisphere_in_a_ring() -> void:
	var n: Node3D = _make()
	var mi: MeshInstance3D = _mesh(n)
	var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
	expect(b.size.x > 2.2 and b.size.x < 2.3, "ring outer diameter near 2.24 m: %s" % b.size.x)
	expect(absf(b.size.y - b.size.x) < 0.01, "round: height %s, width %s" % [b.size.y, b.size.x])
	expect(absf(b.get_center().x) < 0.01 and absf(b.get_center().y) < 0.01, "centred on the ring axis")
	expect_near(b.position.z, -1.1, 0.01, "the bubble reaches 1.1 m toward -Z")
	expect(b.end.z > 0.0 and b.end.z < 0.1, "the ring stands just behind its plane: %s" % b.end.z)
	n.queue_free()


func test_roles_are_glass_and_hull_metal() -> void:
	var n: Node3D = _make()
	var roles: Array[String] = _roles(_mesh(n).mesh)
	expect(roles.size() == 2, "two surfaces: %s" % [roles])
	expect(roles.has("glass") and roles.has("hull_metal"), "roles glass and hull_metal: %s" % [roles])
	n.queue_free()


func test_triangles_within_budget_and_stated() -> void:
	var n: Node3D = _make()
	var mesh: Mesh = _mesh(n).mesh
	var total: int = 0
	for s: int in mesh.get_surface_count():
		total += (mesh.surface_get_array_len(s) if mesh.surface_get_array_index_len(s) == 0 else mesh.surface_get_array_index_len(s)) / 3
	expect(total > 0 and total <= TRIANGLE_BUDGET, "%d triangles, budget %d" % [total, TRIANGLE_BUDGET])
	expect(_entry_text().contains("triangles: %d" % total), "the entry states %d triangles" % total)
	n.queue_free()


func test_entry_records_the_interface_frame() -> void:
	var t: String = _entry_text()
	for key: String in ["ring_centre_mm", "ring_axis", "ring_outer_diameter_mm", "clear_opening_mm"]:
		expect(t.contains(key), "entry has %s" % key)
	var m: RegEx = RegEx.create_from_string("clear_opening_mm: ([0-9.]+)")
	var r: RegExMatch = m.search(t)
	expect(r != null and r.get_string(1).to_float() >= 1900.0, "clear opening at least 1.9 m: %s" % (r.get_string(1) if r != null else "missing"))
