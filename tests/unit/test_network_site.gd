extends TestCase
## NetworkSite: cables per line, 2 m sampling, embedding by surface, route markers, re-seating, culling.
## A constructed 400 m map stands in for the generator: soft sediment flat for z < 0, a steep rocky ramp for z > 0.

const CELL: float = 10.0
const N: int = 41
const SEED: int = 4242
const SOFT_Z: float = -150.0
const ROCK_Z: float = 150.0


func _output() -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(N, N, CELL)
	out.sediment = TerrainGrid.create(N, N, CELL)
	for j: int in range(N):
		for i: int in range(N):
			var z: float = out.height.z_of(j)
			out.height.set_cell(i, j, -200.0 + (z * 2.0 if z > 0.0 else 0.0))
			out.sediment.set_cell(i, j, 0.0 if z > 0.0 else 3.0)
	out.start = Vector3(-150.0, -150.0, -200.0)
	return out


func _preset() -> MapPreset:
	var p: MapPreset = MapPreset.new()
	p.width_m = (N - 1) * CELL
	p.length_m = (N - 1) * CELL
	p.tile_cells = 32
	return p


func _line(id: int, gauge: int, z: float, with_markers: bool = true) -> NetworkLine:
	var l: NetworkLine = NetworkLine.new()
	l.id = id
	l.gauge = gauge
	for k: int in range(0, 41):
		l.polyline.append(Vector3(-100.0 + k * 5.0, -200.0, z))
	if with_markers:
		l.markers.append(Vector3(-50.0, -200.0, z + 3.0))
		l.markers.append(Vector3(50.0, -200.0, z + 3.0))
	return l


func _record() -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	r.lines.append(_line(1, 2, SOFT_Z))
	r.lines.append(_line(2, 1, ROCK_Z))
	return r


func _make(detail: bool = false) -> Array:
	var ts: TerrainSite = TerrainSite.new()
	ts.build(_output())
	if detail:
		ts.begin_detail(StationList.new(), _preset(), TerrainRules.new(), SEED, 70.0)
	var ns: NetworkSite = NetworkSite.new()
	ns.build(_record(), ts)
	return [ns, ts]


func _free(a: Array) -> void:
	(a[0] as NetworkSite).free()
	(a[1] as TerrainSite).free()


func test_one_cable_group_per_line_and_trunk_is_heavier() -> void:
	var a: Array = _make()
	var ns: NetworkSite = a[0]
	expect_eq(ns.line_count(), 2)
	expect(not ns.cable_pieces(1).is_empty() and not ns.cable_pieces(2).is_empty(), "each line has pieces")
	expect(ns.cable_radius(1) > ns.cable_radius(2), "trunk radius is larger than field")
	var trunk: AABB = ns.cable_pieces(1)[0].mesh.get_aabb()
	var field: AABB = ns.cable_pieces(2)[0].mesh.get_aabb()
	expect(trunk.size.z > field.size.z, "trunk cross-section is larger (%.3f vs %.3f)" % [trunk.size.z, field.size.z])
	_free(a)


func test_samples_are_at_most_two_metres_apart() -> void:
	var a: Array = _make()
	var ns: NetworkSite = a[0]
	for id: int in [1, 2]:
		var pts: PackedVector3Array = ns.cable_points(id)
		expect(pts.size() > 100, "resampled finer than the route's 5 m")
		for k: int in range(1, pts.size()):
			var d: float = Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z).length()
			expect(d <= 2.0 + 0.0001, "gap %.3f" % d)
	_free(a)


func test_cable_is_bedded_by_surface_and_never_above_ground() -> void:
	var a: Array = _make()
	var ns: NetworkSite = a[0]
	var ts: TerrainSite = a[1]
	var tune: CableTuning = ns.tuning
	for id: int in [1, 2]:
		var r: float = ns.cable_radius(id)
		var expected: float = tune.embed_soft * r if id == 1 else tune.embed_rock * r
		for p: Vector3 in ns.cable_points(id):
			var depth: float = ts.height_at(p.x, p.z) - p.y
			expect(depth > 0.0, "centre below ground")
			expect(depth <= r + 0.0001, "depth never exceeds the radius")
			expect_near(depth, expected, 0.01)
	expect(tune.embed_soft > tune.embed_rock, "soft ground is deeper than rock")
	_free(a)


func test_sediment_thickness_limits_soft_depth() -> void:
	var t: CableTuning = CableTuning.new()
	var r: float = 0.1
	expect_near(t.embed_depth(r, 0.0, 10.0), t.embed_soft * r, 0.0001)
	expect_near(t.embed_depth(r, 0.0, 0.02), 0.02, 0.0001)
	expect_near(t.embed_depth(r, 0.0, 0.0), t.embed_rock * r, 0.0001)
	expect_near(t.embed_depth(r, 1.0, 10.0), t.embed_rock * r, 0.0001)


func test_one_marker_view_per_line_at_marker_positions() -> void:
	var a: Array = _make()
	var ns: NetworkSite = a[0]
	var rec: NetworkRecord = _record()
	for l: NetworkLine in rec.lines:
		var v: RouteMarkerView = ns.marker_view(l.id)
		expect(v != null, "view for line %d" % l.id)
		expect_eq(v.line_id, l.id)
		expect_eq(v.marker_count(), l.markers.size())
		var k: int = 0
		for c: Node in v.get_children():
			var m: MeshInstance3D = c as MeshInstance3D
			expect_near(m.position.x, l.markers[k].x, 0.0001)
			expect_near(m.position.z, l.markers[k].z, 0.0001)
			k += 1
	_free(a)


func test_detail_tile_reseats_cables_and_markers() -> void:
	var a: Array = _make(true)
	var ns: NetworkSite = a[0]
	var ts: TerrainSite = a[1]
	var before: PackedVector3Array = ns.cable_points(1).duplicate()
	var mark_before: float = ns.marker_view(1).get_child(0).position.y
	ts.finish_detail()
	var after: PackedVector3Array = ns.cable_points(1)
	var moved: int = 0
	for k: int in range(after.size()):
		var s: Vector2 = ts.surface_at(after[k].x, after[k].z)
		var want: float = ts.height_at(after[k].x, after[k].z) - ns.tuning.embed_depth(ns.cable_radius(1), s.x, s.y)
		expect_near(after[k].y, want, 0.0001)
		if absf(after[k].y - before[k].y) > 0.01:
			moved += 1
	expect(moved > after.size() / 4, "cable followed the detail ground (%d moved)" % moved)
	var mark: MeshInstance3D = ns.marker_view(1).get_child(0) as MeshInstance3D
	expect_near(mark.position.y, ts.height_at(mark.position.x, mark.position.z) + ns.tuning.marker_lift_m, 0.0001)
	expect(absf(mark.position.y - mark_before) > 0.01, "marker moved")
	_free(a)


func test_pieces_past_fog_distance_are_hidden() -> void:
	var a: Array = _make()
	var ns: NetworkSite = a[0]
	var ts: TerrainSite = a[1]
	ts.fog_distance = 60.0
	ts.fog_margin = 10.0
	ns.update_focus(Vector3(-100.0, -190.0, SOFT_Z))
	var pieces: Array[MeshInstance3D] = ns.cable_pieces(1)
	expect(pieces.size() > 2, "several pieces")
	expect(pieces[0].visible, "near piece shown")
	expect(not pieces[pieces.size() - 1].visible, "far piece hidden")
	expect(not ns.cable_pieces(2)[0].visible, "the other line is far in z")
	ns.update_focus(Vector3(100.0, -190.0, SOFT_Z))
	expect(not pieces[0].visible and pieces[pieces.size() - 1].visible, "culling follows the viewer")
	_free(a)
