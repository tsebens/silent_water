extends TestCase
## NetworkSite: cables per line, 2 m sampling, seating by surface, armour bands, route markers, re-seating, culling.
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


func test_samples_are_no_further_apart_than_the_step() -> void:
	var a: Array = _make()
	var ns: NetworkSite = a[0]
	for id: int in [1, 2]:
		var pts: PackedVector3Array = ns.cable_points(id)
		expect(pts.size() > 100, "resampled finer than the route's 5 m")
		for k: int in range(1, pts.size()):
			var d: float = Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z).length()
			expect(d <= ns.tuning.sample_step_m + 0.0001, "gap %.3f" % d)
	_free(a)


func test_cable_lies_on_the_ground_and_sinks_by_surface() -> void:
	var a: Array = _make()
	var ns: NetworkSite = a[0]
	var ts: TerrainSite = a[1]
	var tune: CableTuning = ns.tuning
	for id: int in [1, 2]:
		var r: float = ns.cable_radius(id)
		var expected: float = (tune.sink_soft if id == 1 else tune.sink_rock) * r * 2.0
		for p: Vector3 in ns.cable_points(id):
			var sunk: float = ts.mesh_height_at(p.x, p.z) - (p.y - r)
			expect(sunk <= expected + 0.0001, "never sunk further than the surface allows")
			expect(p.y > ts.mesh_height_at(p.x, p.z), "the centre is above the ground, so most of the cable shows")
			# Both lines run along level ground (the ramp's contour), so the cable touches all the way.
			expect_near(sunk, expected, 0.01)
	expect(tune.sink_soft > tune.sink_rock, "soft ground takes more of the cable than rock")
	expect(tune.sink_soft < 0.5, "less than half the cable is ever buried")
	_free(a)


func test_sediment_thickness_limits_soft_depth() -> void:
	var t: CableTuning = CableTuning.new()
	var r: float = 0.1
	expect_near(t.sink_depth(r, 0.0, 10.0), t.sink_soft * r * 2.0, 0.0001)
	expect_near(t.sink_depth(r, 0.0, 0.02), 0.02, 0.0001)
	expect_near(t.sink_depth(r, 0.0, 0.0), t.sink_rock * r * 2.0, 0.0001)
	expect_near(t.sink_depth(r, 1.0, 10.0), t.sink_rock * r * 2.0, 0.0001)
	expect_near(t.centre_lift(r, 1.0, 10.0), r - t.sink_rock * r * 2.0, 0.0001)


func test_tube_is_round_closed_and_carries_uvs_in_metres() -> void:
	var pts: PackedVector3Array = PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, 2), Vector3(0, 0, 4)])
	var m: ArrayMesh = CableMesh.tube(pts, 0.1, 10, 7.0, true, true)
	var arr: Array = m.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	expect_eq(verts.size(), 3 * 11 + 2 * 11, "three rings with a doubled seam, and two caps")
	expect_eq(uvs.size(), verts.size())
	expect_near(uvs[0].y, 7.0, 0.0001, "v starts at the given distance")
	expect_near(uvs[2 * 11].y, 11.0, 0.0001, "v is metres along the cable")
	expect_near(uvs[10].x, 1.0, 0.0001, "u runs once around")
	var open_ends: ArrayMesh = CableMesh.tube(pts, 0.1, 10)
	expect_eq((open_ends.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), 33, "no caps by default")
	expect(_faces_outward(m), "the tube's faces and caps face outward")
	expect(_faces_outward(CableMesh.band(0.1, 0.12, 0.2, 10)), "a band's faces face outward")
	var box: AABB = m.get_aabb()
	expect_near(box.size.x, 0.2, 0.001, "as wide as the diameter")


## True when every triangle of [param m] is wound clockwise seen from the side its vertex normals point to (Godot's
## front face), so the surface is drawn from outside and culled from inside.
func _faces_outward(m: ArrayMesh) -> bool:
	var arr: Array = m.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = PackedInt32Array()
	if arr[Mesh.ARRAY_INDEX] != null:
		idx = arr[Mesh.ARRAY_INDEX]
	else:
		for k: int in v.size():
			idx.append(k)
	for t: int in range(0, idx.size(), 3):
		var a: int = idx[t]
		var b: int = idx[t + 1]
		var c: int = idx[t + 2]
		if (v[b] - v[a]).cross(v[c] - v[a]).dot(n[a] + n[b] + n[c]) >= 0.0:
			return false
	return true


func test_armour_bands_follow_the_table_spacing_across_pieces() -> void:
	var a: Array = _make()
	var ns: NetworkSite = a[0]
	for id: int in [1, 2]:
		var gauge: int = 2 if id == 1 else 1
		var spacing: float = CableGauges.band_spacing_for(gauge)
		expect(spacing > 0.0, "the table spaces the bands")
		var bands: Array[MultiMeshInstance3D] = ns.cable_bands(id)
		expect_eq(bands.size(), ns.cable_pieces(id).size(), "one band set per piece")
		var pts: PackedVector3Array = ns.cable_points(id)
		var length: float = 0.0
		for k: int in range(1, pts.size()):
			length += pts[k].distance_to(pts[k - 1])
		var lengths: PackedFloat32Array = PackedFloat32Array([0.0])
		for k: int in range(1, pts.size()):
			lengths.append(lengths[k - 1] + pts[k].distance_to(pts[k - 1]))
		var count: int = 0
		for b: MultiMeshInstance3D in bands:
			count += b.multimesh.instance_count
			expect_near(b.visibility_range_end, ns.tuning.band_range_m, 0.001)
		expect(absi(count - int(length / spacing)) <= 1, "one band every %.2f m (%d on %.0f m)" % [spacing, count, length])
		# The headless renderer keeps no instance transforms, so the placement is checked on the helper: the cable cut
		# into three stretches, as the site cuts it into pieces.
		var all: Array[Transform3D] = []
		var cuts: Array[int] = [0, 17, 40, pts.size() - 1]
		for c: int in range(cuts.size() - 1):
			all.append_array(CableMesh.band_transforms(pts, lengths, cuts[c], cuts[c + 1], spacing))
		expect_eq(all.size(), count, "the pieces hold what the helper places")
		for n: int in range(1, all.size()):
			expect_near(all[n].origin.distance_to(all[n - 1].origin), spacing, 0.02, "even across the joins")
		expect(all[0].basis.z.is_equal_approx(Vector3.RIGHT), "a band's axis runs along the cable")
		expect_near(all[0].basis.determinant(), 1.0, 0.001, "not mirrored")
		var band_box: AABB = bands[0].multimesh.mesh.get_aabb()
		expect(band_box.size.x > ns.cable_radius(id) * 2.0, "a band stands proud of the cable")
	_free(a)


func test_a_lighter_cable_drapes_over_a_heavier_one_it_crosses() -> void:
	var ts: TerrainSite = TerrainSite.new()
	ts.build(_output())
	var r: NetworkRecord = NetworkRecord.new()
	var field: NetworkLine = NetworkLine.new()  # along z at x = 0, listed first but laid second
	field.id = 1
	field.gauge = 1
	for k: int in range(0, 21):
		field.polyline.append(Vector3(0.0, -200.0, SOFT_Z - 50.0 + k * 5.0))
	r.lines.append(field)
	r.lines.append(_line(2, 3, SOFT_Z, false))  # hub, along x
	var ns: NetworkSite = NetworkSite.new()
	ns.build(r, ts)
	var hub_r: float = ns.cable_radius(2)
	var field_r: float = ns.cable_radius(1)
	var ground_rest: float = ns.cable_points(1)[0].y
	var hub_y: float = ns.cable_points(2)[0].y
	var over: float = -INF
	var lifted: float = 0.0
	var pts: PackedVector3Array = ns.cable_points(1)
	for k: int in pts.size():
		if absf(pts[k].z - SOFT_Z) < 0.3:
			over = maxf(over, pts[k].y)
		if pts[k].y > ground_rest + 0.01:
			lifted = maxf(lifted, absf(pts[k].z - SOFT_Z))
	expect(over >= hub_y + hub_r + field_r - 0.001, "the field cable clears the hub cable (%.3f over %.3f)" % [over, hub_y])
	expect(lifted > hub_r + field_r + 0.2, "and leaves the ground either side to do it (%.2f m)" % lifted)
	expect(lifted < 8.0, "but only near the crossing")
	for p: Vector3 in ns.cable_points(2):
		expect_near(p.y, hub_y, 0.001, "the hub cable, laid first, stays on the ground")
	expect_near(pts[0].y, ground_rest, 0.001)
	ns.free()
	ts.free()


func test_mesh_height_is_on_the_drawn_triangle() -> void:
	expect_near(TerrainTile.triangle_height(0.0, 1.0, 1.0, 0.0, 0.5, 0.5), 1.0, 1.0e-6, "on the diagonal the mesh keeps")
	expect_near(TerrainTile.triangle_height(0.0, 1.0, 1.0, 0.0, 0.25, 0.25), 0.5, 1.0e-6)
	expect_near(TerrainTile.triangle_height(0.0, 1.0, 1.0, 0.0, 0.75, 0.75), 0.5, 1.0e-6)
	expect_near(TerrainTile.triangle_height(2.0, 3.0, 5.0, 7.0, 1.0, 1.0), 7.0, 1.0e-6)
	var a: Array = _make()
	var ts: TerrainSite = a[1]
	expect_near(ts.mesh_height_at(13.0, SOFT_Z), ts.height_at(13.0, SOFT_Z), 1.0e-4, "agree on a plane")
	_free(a)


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
			var m: Node3D = c as Node3D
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
		var rest: float = ts.mesh_height_at(after[k].x, after[k].z) + ns.tuning.centre_lift(ns.cable_radius(1), s.x, s.y)
		expect(after[k].y >= rest - 0.0001, "never below where it would rest on the detail ground")
		if absf(after[k].y - before[k].y) > 0.01:
			moved += 1
	expect(moved > after.size() / 4, "cable followed the detail ground (%d moved)" % moved)
	var mark: Node3D = ns.marker_view(1).get_child(0) as Node3D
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


# -- Junction vaults and breaks ------------------------------------------------------

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")


func _junction(id: int, size: int, pos: Vector3, facing: float, lines: Array) -> NetworkJunction:
	var j: NetworkJunction = NetworkJunction.new()
	j.id = id
	j.size = size as NetworkJunction.Size
	j.position = pos
	j.facing = facing
	for l: int in lines:
		j.line_ids.append(l)
		j.breaker_states.append(NetworkJunction.BreakerState.CLOSED)
	return j


func _vault_record() -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	r.junctions.append(_junction(1, NetworkJunction.Size.HUB, Vector3(-100.0, -200.0, SOFT_Z), 0.5, [1, 3]))
	r.junctions.append(_junction(2, NetworkJunction.Size.TRUNK, Vector3(100.0, -200.0, SOFT_Z), 1.0, [2]))
	r.junctions.append(_junction(3, NetworkJunction.Size.FIELD, Vector3(0.0, -200.0, ROCK_Z), -0.7, []))
	var a: NetworkLine = _line(1, 2, SOFT_Z, false)
	a.from_junction = 1
	a.to_junction = 2
	a.break_at_m = 37.0
	var b: NetworkLine = _line(2, 1, SOFT_Z + 20.0, false)
	b.from_junction = 2
	b.to_junction = 3
	var c: NetworkLine = _line(3, 1, SOFT_Z + 40.0, false)
	c.from_junction = 1
	c.to_junction = 3
	r.lines.append_array([a, b, c])
	return r


func _vault_site() -> Array:
	var ts: TerrainSite = TerrainSite.new()
	ts.build(_output())
	var ns: NetworkSite = NetworkSite.new()
	ns.build(_vault_record(), ts)
	return [ns, ts]


func test_one_vault_per_junction_at_record_position_and_facing() -> void:
	var a: Array = _vault_site()
	var ns: NetworkSite = a[0]
	var ts: TerrainSite = a[1]
	var rec: NetworkRecord = _vault_record()
	expect_eq(ns.vault_count(), 3)
	for j: NetworkJunction in rec.junctions:
		var v: JunctionVault = ns.vault(j.id)
		expect(v != null, "vault %d" % j.id)
		expect_near(v.position.x, j.position.x, 0.0001)
		expect_near(v.position.z, j.position.z, 0.0001)
		expect_near(v.position.y, ts.height_at(j.position.x, j.position.z), 0.0001)
		expect_near(v.rotation.y, j.facing, 0.0001)
		expect_eq(v.bay_count(), j.line_ids.size(), "bay count of %d" % j.id)
		for lid: int in j.line_ids:
			expect(v.bay(lid) != null and v.bay(lid).line_id == lid, "bay for line %d" % lid)
	_free(a)


func test_hub_and_trunk_have_docks_and_field_has_a_socket() -> void:
	var a: Array = _vault_site()
	var ns: NetworkSite = a[0]
	for id: int in [1, 2]:
		var v: JunctionVault = ns.vault(id)
		expect(v.dock != null and v.dock.can_dock(), "dock on %d" % id)
		expect(v.socket == null, "no socket on %d" % id)
	var f: JunctionVault = ns.vault(3)
	expect(f.socket != null and f.socket.accepts_lead(), "socket on field")
	expect(f.dock == null, "no dock on field")
	_free(a)


const POSITION_TOL_M: float = 0.01
const SCENE_PATHS: Array[String] = [
	"res://assets/models/facilities/field_junction/field_junction.tscn",
	"res://assets/models/facilities/trunk_junction/trunk_junction.tscn",
	"res://assets/models/facilities/hub_junction/hub_junction.tscn",
	"res://assets/models/facilities/power_plant/power_plant.tscn",
]


func _has_network_dressing(n: Node) -> bool:
	for c: Node in n.get_children():
		var nm: String = String(c.name).to_lower()
		if nm.begins_with("cable_") or nm.begins_with("markers_") or nm.contains("post") or c is RouteMarkerView:
			return true
		if _has_network_dressing(c):
			return true
	return false


func test_each_junction_instances_its_size_scene_without_cables_or_markers() -> void:
	var a: Array = _vault_site()
	var ns: NetworkSite = a[0]
	for id: int in [1, 2, 3]:
		var v: JunctionVault = ns.vault(id)
		var size: int = v.junction.size
		expect_eq(v.scene.scene_file_path, SCENE_PATHS[size], "scene of junction %d" % id)
		expect(not _has_network_dressing(v.scene), "no cable or marker nodes in junction %d" % id)
		for c: Node in v.get_children():
			expect(not (c is MeshInstance3D), "no greybox mesh on %d" % id)
	_free(a)


func test_breakers_sit_in_the_hatch_in_gland_order_and_parts_on_their_anchors() -> void:
	var a: Array = _vault_site()
	var ns: NetworkSite = a[0]
	var v: JunctionVault = ns.vault(1)
	# Gland order is the reverse of the line list here: line 3 first, then line 1.
	v.free()
	var j: NetworkJunction = _junction(9, NetworkJunction.Size.HUB, Vector3.ZERO, 0.0, [1, 3, 5])
	j.gland_ids = PackedInt32Array([2, 0, 1])
	var w: JunctionVault = JunctionVault.new()
	w.build(j, null, null)
	var hatch: Vector3 = w.anchor(&"breaker_bay").position
	var xs: Array[float] = []
	for lid: int in [3, 5, 1]:
		var bay: BreakerBay = w.bay(lid)
		expect(bay != null, "bay for line %d" % lid)
		xs.append(bay.position.x)
		expect(absf(bay.position.x - hatch.x) <= JunctionVault.HATCH_WIDTH_M * 0.5, "bay %d inside the hatch width" % lid)
		expect_near(bay.position.y, hatch.y, POSITION_TOL_M)
		expect(absf(bay.position.z - hatch.z) <= JunctionVault.BAY_PROUD_M + POSITION_TOL_M, "bay %d on the hatch face" % lid)
	expect(xs[0] < xs[1] and xs[1] < xs[2], "breakers ordered by gland")
	expect(w.readout.position.distance_to(w.anchor(&"readout").position) <= JunctionVault.BAY_PROUD_M + POSITION_TOL_M, "readout on its anchor")
	expect(w.hum.position.distance_to(w.anchor(&"vault").position) <= POSITION_TOL_M, "hum on `vault`")
	expect(w.dock != null and w.dock.can_dock() and w.anchor(&"sub_dock") != null, "dock and its `sub_dock` anchor")
	expect(w.anchor(&"beacon") != null, "strobe anchor present")
	w.free()
	var f: JunctionVault = JunctionVault.new()
	f.build(_junction(10, NetworkJunction.Size.FIELD, Vector3.ZERO, 0.0, [1]), null, null)
	expect(f.socket.position.distance_to(f.anchor(&"lead_socket").position) <= POSITION_TOL_M, "socket on `lead_socket`")
	f.free()
	_free(a)


func test_vault_body_collides_on_world_layer_and_bays_stay_grabbable() -> void:
	var a: Array = _vault_site()
	var ns: NetworkSite = a[0]
	for id: int in [1, 2, 3]:
		var v: JunctionVault = ns.vault(id)
		expect(v.body != null and v.body.collision_layer == JunctionVault.WORLD_LAYER, "world-layer body on %d" % id)
		var shape: CollisionShape3D = v.body.get_child(0) as CollisionShape3D
		var box: BoxShape3D = shape.shape as BoxShape3D
		expect(box != null and box.size.x > 1.0 and box.size.y > 0.5 and box.size.z > 1.0, "body box has volume on %d" % id)
		for lid: int in v.junction.line_ids:
			var grab: StaticBody3D = v.bay(lid).get_node("Grab") as StaticBody3D
			expect_eq(grab.collision_layer, JunctionVault.GRAB_LAYER, "bay grab layer")
	_free(a)


func test_splice_point_at_each_break_only() -> void:
	var a: Array = _vault_site()
	var ns: NetworkSite = a[0]
	var ts: TerrainSite = a[1]
	var sp: BreakSpark = ns.splice_point(1)
	expect(sp != null, "splice point on the broken line")
	var want: Vector3 = BreakSpark.position_along(_vault_record().line(1).polyline, 37.0)
	expect_near(sp.position.x, want.x, 0.0001)
	expect_near(sp.position.z, want.z, 0.0001)
	expect_near(sp.position.y, ts.height_at(want.x, want.z) + ns.tuning.marker_lift_m, 0.0001)
	expect_eq(sp.line_id, 1)
	expect(ns.splice_point(2) == null and ns.splice_point(3) == null, "none on whole lines")
	_free(a)


func test_game_bay_resets_breaker_and_splice_point_splices() -> void:
	var saved: bool = DiveTerrain.with_network
	DiveTerrain.with_network = true
	var game: Game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	var net: NetworkSystem = game.get_tree().get_first_node_in_group(NetworkSystem.GROUP) as NetworkSystem
	var ns: NetworkSite = game.get_node_or_null("World/NetworkSite") as NetworkSite
	expect(net != null and ns != null, "network and site built")
	if net != null and ns != null:
		var rec: NetworkRecord = DiveTerrain.output(game.site_seed).network
		expect_eq(ns.vault_count(), rec.junctions.size(), "a vault per junction")
		var bay: BreakerBay = null
		for j: NetworkJunction in rec.junctions:
			if not j.line_ids.is_empty():
				bay = ns.vault(j.id).bay(j.line_ids[0])
				break
		expect(bay != null, "a bay exists")
		if bay != null:
			net.call(&"_apply", bay.line_id, NetworkSystem.BreakerState.TRIPPED)
			expect_eq(net.breaker_state(bay.line_id), NetworkSystem.BreakerState.TRIPPED)
			bay.begin_interaction()
			expect_eq(net.breaker_state(bay.line_id), NetworkSystem.BreakerState.ON, "reset through the bay")
		for l: NetworkLine in rec.lines:
			if l.has_break():
				var sp: BreakSpark = ns.splice_point(l.id)
				expect(sp != null, "splice point for line %d" % l.id)
				sp.refresh()
				expect(sp.is_broken, "broken before")
				sp.complete_splice()
				expect(not net.splice_is_broken(l.id), "line whole after splicing")
				break
	game.free()
	DiveTerrain.with_network = saved


# -- Glands ---------------------------------------------------------------------------

## A hub cable between two hub glands on flat sediment, straight out along gland 0's axis of the first.
func _gland_site() -> Array:
	var r: NetworkRecord = NetworkRecord.new()
	var ja: NetworkJunction = _junction(1, NetworkJunction.Size.HUB, Vector3(-100.0, -200.0, SOFT_Z), 0.3, [1])
	ja.gland_ids.append(0)
	var jb: NetworkJunction = _junction(2, NetworkJunction.Size.HUB, Vector3(60.0, -200.0, SOFT_Z - 40.0), 2.0, [1])
	jb.gland_ids.append(0)
	r.junctions.append_array([ja, jb])
	var l: NetworkLine = NetworkLine.new()
	l.id = 1
	l.gauge = 3
	l.from_junction = 1
	l.to_junction = 2
	var a: Vector3 = NetworkStage.gland_tip(ja, 0)
	var b: Vector3 = NetworkStage.gland_tip(jb, 0)
	for k: int in range(0, 61):
		l.polyline.append(a.lerp(b, k / 60.0))
	r.lines.append(l)
	var ts: TerrainSite = TerrainSite.new()
	ts.build(_output())
	var ns: NetworkSite = NetworkSite.new()
	ns.build(r, ts)
	return [ns, ts]


func test_a_cable_leaves_its_gland_level_at_the_stub_tip_and_eases_down() -> void:
	var a: Array = _gland_site()
	var ns: NetworkSite = a[0]
	var ts: TerrainSite = a[1]
	var pts: PackedVector3Array = ns.cable_points(1)
	var r: float = CableGauges.bend_radius_for(3)
	var tip: float = ts.height_at(-100.0, SOFT_Z) + GlandTable.exit_height(NetworkJunction.Size.HUB)
	var s: Vector2 = ts.surface_at(pts[pts.size() / 2].x, pts[pts.size() / 2].z)
	var rest: float = ts.mesh_height_at(pts[pts.size() / 2].x, pts[pts.size() / 2].z) + ns.tuning.centre_lift(ns.cable_radius(1), s.x, s.y)
	for end: int in [0, 1]:
		var at: Array[int] = []
		for k: int in range(pts.size()):
			at.append(k if end == 0 else pts.size() - 1 - k)
		var p0: Vector3 = pts[at[0]]
		expect(absf(p0.y - tip) < 0.01, "end %d clamped at the plug's end: %.3f, want %.3f" % [end, p0.y, tip])
		var p1: Vector3 = pts[at[1]]
		var run: float = Vector2(p1.x - p0.x, p1.z - p0.z).length()
		# Level at the tip, then bending at most at its limit: over one step the chord falls no more than run / 2r.
		expect(absf(p1.y - p0.y) / run <= run / (2.0 * r) + 0.005, "end %d leaves level: slope %.3f" % [end, (p1.y - p0.y) / run])
		var down: float = INF
		for k: int in range(1, pts.size()):
			var q: Vector3 = pts[at[k]]
			if absf(q.y - rest) < 0.005:
				down = Vector2(q.x - p0.x, q.z - p0.z).length()
				break
		var want: float = 2.0 * sqrt(r * (tip - rest))
		expect(down < want + 1.0, "end %d on the seabed %.2f m out (no tighter than %.1f m bends: about %.2f m)" % [end, down, r, want])
	# Nowhere bent tighter than the cable allows, the drop at the glands included.
	var dist: PackedFloat64Array = PackedFloat64Array()
	var ys: PackedFloat64Array = PackedFloat64Array()
	for k: int in range(pts.size()):
		dist.append(0.0 if k == 0 else dist[k - 1] + Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z).length())
		ys.append(pts[k].y)
	expect(CableLay.max_curvature(dist, ys) <= 1.0 / r * 1.05, "bend %.3f against %.3f" % [CableLay.max_curvature(dist, ys), 1.0 / r])
	_free(a)


func test_only_glands_with_a_line_hold_a_plug() -> void:
	var a: Array = _vault_site()
	var ns: NetworkSite = a[0]
	var rec: NetworkRecord = _vault_record()
	for j: NetworkJunction in rec.junctions:
		var v: JunctionVault = ns.vault(j.id)
		for g: int in range(GlandTable.count(j.size)):
			var plug: Node3D = v.scene.get_node(NodePath(String(GlandTable.NAMES[j.size][g]) + "/Plug")) as Node3D
			expect_eq(plug.visible, g < j.line_ids.size(), "junction %d gland %d plug" % [j.id, g])
	_free(a)


## A plant's vault (#2363): its scene, its breakers in its hatch, its own collision body on the world layer that
## leaves the sub's hover point and the cube's plinth top clear, and its lamp.
func test_power_plant_vault() -> void:
	var j: NetworkJunction = _junction(4, NetworkJunction.Size.PLANT, Vector3.ZERO, 0.0, [7])
	j.gland_ids = PackedInt32Array([0])
	var v: JunctionVault = JunctionVault.new()
	v.build(j, null, null)
	expect_eq(v.scene.scene_file_path, SCENE_PATHS[NetworkJunction.Size.PLANT])
	expect_eq(v.bay_count(), 1)
	var hatch: Vector3 = v.anchor(&"breaker_bay").position
	expect(v.bay(7).position.distance_to(hatch) <= JunctionVault.BAY_PROUD_M + POSITION_TOL_M, "breaker in the plant's hatch")
	expect(v.dock != null and v.dock.can_dock(), "the sub docks at a plant")
	expect(v.body != null and v.body.collision_layer == JunctionVault.WORLD_LAYER and v.body.collision_mask == 0,
			"the plant's own body on the world layer")
	expect(v.body.get_child_count() >= 5, "a box per massing element")
	var hover: Vector3 = v.anchor(&"sub_hover").position
	var hatch_face: Vector3 = v.anchor(&"plant_hatch").position
	for c: Node in v.body.get_children():
		var cs: CollisionShape3D = c as CollisionShape3D
		var box: BoxShape3D = cs.shape as BoxShape3D
		var aabb: AABB = AABB(cs.position - box.size / 2.0, box.size)
		expect(not aabb.has_point(hover), "%s clear of the sub's hover point" % cs.name)
		expect(not aabb.grow(-0.01).has_point(hatch_face + Vector3(0.0, 0.0, -0.5)), "%s clear of the water at the hatch" % cs.name)
	expect(v.lamp != null and v.lamp.meshes().size() > 0, "the stack lamp is driven")
	v.free()


func test_junction_lamp_dark_without_power() -> void:
	var holder: Node3D = Node3D.new()
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	holder.add_child(mi)
	var lamp: JunctionLamp = JunctionLamp.new()
	lamp.lamp = holder
	lamp.set_lit(false)
	expect(not lamp.lit and mi.material_override != null, "dark: an override")
	var mat: StandardMaterial3D = mi.material_override as StandardMaterial3D
	expect(mat != null and not mat.emission_enabled, "dark: no emission")
	lamp.set_lit(true)
	expect(lamp.lit and mi.material_override == null, "lit: the lamp's own role material")
	expect(not JunctionLamp.should_light(null, 0), "no graph, no light")
	lamp.free()
	holder.free()
