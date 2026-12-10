extends TestCase
## CableGauges: the gauge table, CableTuning reading it, and NetworkSite building one cable per gauge from it.

const N: int = 41
const CELL: float = 10.0


func _site(gauge: int) -> Array:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(N, N, CELL)
	out.sediment = TerrainGrid.create(N, N, CELL)
	for j: int in range(N):
		for i: int in range(N):
			out.height.set_cell(i, j, -200.0)
			out.sediment.set_cell(i, j, 3.0)
	out.start = Vector3(-150.0, -150.0, -200.0)
	var ts: TerrainSite = TerrainSite.new()
	ts.build(out)
	var l: NetworkLine = NetworkLine.new()
	l.id = 1
	l.gauge = gauge
	for k: int in range(0, 41):
		l.polyline.append(Vector3(-100.0 + k * 5.0, -200.0, 0.0))
	var r: NetworkRecord = NetworkRecord.new()
	r.lines.append(l)
	var ns: NetworkSite = NetworkSite.new()
	ns.build(r, ts)
	return [ns, ts]


func test_table_has_three_gauges_each_about_double() -> void:
	expect_eq(CableGauges.count(), 3)
	var f: float = CableGauges.diameter_for(1)
	var t: float = CableGauges.diameter_for(2)
	var h: float = CableGauges.diameter_for(3)
	expect(f >= 0.10 and f <= 0.14, "field about 12 cm")
	expect(t >= 0.18 and t <= 0.22, "trunk about 20 cm")
	expect(h >= 0.28 and h <= 0.36, "hub about 32 cm")
	expect(t / f >= 1.5 and t / f <= 2.5, "trunk about double field")
	expect(h / t >= 1.4 and h / t <= 2.5, "hub about double trunk")


func test_radius_is_half_the_table_diameter() -> void:
	var t: CableTuning = CableTuning.new()
	for g: int in [1, 2, 3]:
		expect_near(t.radius_for(g), CableGauges.diameter_for(g) * 0.5, 0.00001)
	expect_near(t.radius_for(7), CableGauges.diameter_for(3) * 0.5, 0.00001)
	expect(t.sides >= 3, "sides from the table")
	expect(t.role != "", "role from the table")


func test_site_cable_cross_section_matches_table_per_gauge() -> void:
	for g: int in [1, 2, 3]:
		var a: Array = _site(g)
		var ns: NetworkSite = a[0]
		var d: float = CableGauges.diameter_for(g)
		var sides: int = CableGauges.sides_for(g)
		var tol: float = d * (1.0 - cos(PI / sides)) + 0.0005
		expect_near(ns.cable_radius(1), d * 0.5, 0.00001)
		var width: float = ns.cable_pieces(1)[0].mesh.get_aabb().size.z
		expect(absf(width - d) <= tol, "gauge %d width %.4f vs diameter %.4f" % [g, width, d])
		(a[0] as NetworkSite).free()
		(a[1] as TerrainSite).free()


func test_network_source_holds_no_cable_size_literals() -> void:
	for path: String in ["res://src/network/cable_tuning.gd", "res://src/network/presets/cable_tuning.tres"]:
		var text: String = FileAccess.get_file_as_string(path)
		expect(text.find("radius_field") == -1 and text.find("radius_trunk") == -1 and text.find("radius_hub") == -1, "%s has no radius exports" % path)
		expect(text.find("sides = ") == -1 and text.find("role = ") == -1, "%s sets no sides or role" % path)
