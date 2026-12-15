extends TestCase
## The generated air depot exterior (docs/asset_process.md 10, concept #1051): the program's anchors exist, the hand
## valves and gauges are the kit scenes instanced at their service points, the root has no script, and everything
## stands on the program's pad (assets/models/facilities/air_depot/renders/report.txt: x -17..17, z -16..19).

const SCENE: String = "res://assets/models/facilities/air_depot/air_depot.tscn"
const VALVE: String = "res://assets/models/kit/valve_wheel/valve_wheel.tscn"
const GAUGE: String = "res://assets/models/kit/gauge/gauge.tscn"
const ANCHORS: Array[String] = ["arm", "valve_panel", "gauges", "power_cell", "chamber", "charger"]
const PAD_X: Vector2 = Vector2(-17.0, 17.0)
const PAD_Z: Vector2 = Vector2(-16.0, 19.0)
const TRIANGLE_BUDGET: int = 60000
const TOL_M: float = 0.02


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


## The AABB of every mesh under `n`, in the depot's frame.
func _bounds(depot: Node3D, n: Node) -> AABB:
	var out: AABB = AABB()
	var first: bool = true
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		var mi: MeshInstance3D = c as MeshInstance3D
		if mi != null and mi.mesh != null:
			var b: AABB = depot.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
			out = b if first else out.merge(b)
			first = false
		stack.append_array(c.get_children())
	return out


func _instances(anchor: Node, path: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c: Node in anchor.get_children():
		if c is Node3D and (c as Node3D).scene_file_path == path:
			out.append(c as Node3D)
	return out


func test_root_has_no_script() -> void:
	var d: Node3D = _make()
	expect(d.get_script() == null, "the depot root carries no script")


func test_every_function_has_an_anchor() -> void:
	var d: Node3D = _make()
	for a: String in ANCHORS:
		expect(d.get_node_or_null(a) is Marker3D, "anchor %s is a Marker3D" % a)


func test_anchors_sit_where_the_program_puts_them() -> void:
	var d: Node3D = _make()
	var want: Dictionary = {
		"arm": Vector3(0.0, 7.5, -8.0),
		"valve_panel": Vector3(0.0, 2.0, 2.0),
		"gauges": Vector3(0.0, 2.7, 2.0),
		"power_cell": Vector3(8.0, 2.0, 2.0),
	}
	for a: String in want:
		var p: Vector3 = (d.get_node(a) as Node3D).position
		var w: Vector3 = want[a]
		expect(absf(p.x - w.x) < TOL_M and absf(p.y - w.y) < TOL_M and absf(p.z - w.z) < 0.15, "%s at %s (program %s)" % [a, p, w])
	var ch: Vector3 = (d.get_node("chamber") as Node3D).position
	expect(ch.y > 10.0 and ch.y < 13.0 and absf(ch.x) < TOL_M, "chamber anchor is inside the chamber's height")


func test_valves_and_gauges_are_kit_instances_at_their_anchors() -> void:
	var d: Node3D = _make()
	var valves: Array[Node3D] = _instances(d.get_node("valve_panel"), VALVE)
	var gauges: Array[Node3D] = _instances(d.get_node("gauges"), GAUGE)
	expect(valves.size() == 2, "two valve_wheel instances at valve_panel (found %d)" % valves.size())
	expect(gauges.size() == 3, "three gauge instances at gauges (found %d)" % gauges.size())
	for v: Node3D in valves:
		expect(v.global_position.distance_to((d.get_node("valve_panel") as Node3D).global_position) < 1.0, "valve within a metre of its anchor")
	var titles: Array[String] = []
	for g: Node3D in gauges:
		titles.append(String(g.get("title")))
		expect(is_equal_approx(float(g.get("radius")), 0.11), "gauge radius set per instance")
	titles.sort()
	expect(titles == ["AIR", "CHARGE", "O2"], "gauges are titled O2, AIR, CHARGE (%s)" % [titles])


func test_instances_face_the_gantry_side() -> void:
	var d: Node3D = _make()
	for a: String in ["valve_panel", "gauges", "power_cell"]:
		var fwd: Vector3 = (d.get_node(a) as Node3D).global_transform.basis.z
		expect(fwd.z < -0.99, "%s faces -Z, the gantry side (%s)" % [a, fwd])


func test_bounds_sit_inside_the_programs_pad() -> void:
	var d: Node3D = _make()
	var b: AABB = _bounds(d, d)
	expect(b.size.x > 20.0, "the depot is built, not empty (width %.1f m)" % b.size.x)
	expect(b.position.x >= PAD_X.x and b.end.x <= PAD_X.y, "x %.1f..%.1f inside the pad %s" % [b.position.x, b.end.x, PAD_X])
	expect(b.position.z >= PAD_Z.x and b.end.z <= PAD_Z.y, "z %.1f..%.1f inside the pad %s" % [b.position.z, b.end.z, PAD_Z])
	# The baked works carry a 0.4 m skirt below the seabed, so uneven ground never shows a gap under them.
	expect(b.position.y > -0.45, "nothing deeper than the works' skirt under the seabed (%.2f)" % b.position.y)
	expect(b.end.y < 14.0, "nothing above the chamber (top %.1f m)" % b.end.y)


func test_triangles_within_budget() -> void:
	var d: Node3D = _make()
	var tris: int = 0
	for n: Node in d.find_children("*", "MeshInstance3D", true, false):
		var m: Mesh = (n as MeshInstance3D).mesh
		if m == null:
			continue
		for s: int in range(m.get_surface_count()):
			var arr: Array = m.surface_get_arrays(s)
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			tris += (idx as PackedInt32Array).size() / 3 if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	expect(tris > 0 and tris <= TRIANGLE_BUDGET, "%d triangles inside the %d budget (kit instances included)" % [tris, TRIANGLE_BUDGET])


## No cable is modelled (#2465): the charger's power cable is a lead from a gland on its east face off the site.
func test_power_in_is_a_lead_from_the_charger_off_the_site() -> void:
	var site: Node3D = _make()
	var cables: SiteCables = SiteCables.lay_for(site)
	expect(cables != null, "the site's cables are laid")
	if cables != null:
		var pts: PackedVector3Array = cables.cable_points("power_in")
		var r: float = cables.cable_radius("power_in")
		expect(pts.size() > 10, "power_in is laid (%d samples)" % pts.size())
		if pts.size() > 1:
			var plug: Vector3 = SiteCables.end_of(site, site.get_node("Gland_power_in") as Node3D).tip
			var tail: Vector3 = (site.get_node("Lead_power_in") as Node3D).position
			var last: Vector3 = pts[pts.size() - 1]
			expect(pts[0].distance_to(plug) < 0.02, "power_in starts in its gland (%s)" % pts[0])
			expect(Vector2(last.x - tail.x, last.z - tail.z).length() < 0.05 and last.y < -r, "power_in ends under the seabed at its lead point (%s)" % last)
			for p: Vector3 in pts:
				if p.x < 11.9:
					expect(p.y >= 1.0 + r - 0.02, "power_in crosses the yard plinth on top (y %.3f at %s)" % [p.y, p])
	site.queue_free()
