extends TestCase
## Lines run gland exit to gland exit, with the leads at both ends (M5.59).

static var _cache: Dictionary = {}


func _gen(seed_value: int) -> TerrainOutput:
	if _cache.has(seed_value):
		return _cache[seed_value]
	var preset: MapPreset = MapPreset.new()
	preset.width_m = 600.0
	preset.length_m = 1000.0
	var stations: StationList = StationList.new()
	for i: int in 3:
		var e: StationEntry = StationEntry.new()
		e.id = StringName("s%d" % i)
		e.depth_band = Vector2(-500.0, -80.0)
		e.footprint_m = 30.0
		e.max_relief_m = 30.0
		stations.stations.append(e)
	var rules: TerrainRules = TerrainRules.new()
	rules.gate.min_station_share = 0.0
	rules.gate.min_spread = 0.2
	rules.gate.candidate_edge_margin_m = 80.0
	rules.gate.min_separation_m = 150.0
	var o: TerrainOutput = TerrainGenerator.generate(preset, stations, rules, seed_value, null)
	_cache[seed_value] = o
	return o


func _viable() -> TerrainOutput:
	for sd: int in range(1, 12):
		var o: TerrainOutput = _gen(sd)
		if o.ok and o.network != null and not o.network.lines.is_empty():
			return o
	return null


func _plan(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


## [junction, gland index] of each end of [param l]; the end junction is null for an off-map line.
func _ends(rec: NetworkRecord, l: NetworkLine) -> Array:
	var ja: NetworkJunction = rec.junction(l.from_junction)
	var out: Array = [[ja, ja.gland_ids[ja.line_ids.find(l.id)]]]
	if l.to_junction >= 0:
		var jb: NetworkJunction = rec.junction(l.to_junction)
		out.append([jb, jb.gland_ids[jb.line_ids.find(l.id)]])
	else:
		out.append([null, -1])
	return out


## The end of the plug in gland [param g] on [param j], in world space: where a line starts.
func _world_gland(j: NetworkJunction, g: int) -> Vector3:
	var local: Vector3 = GlandTable.exit_of(j.size, g)
	var c: float = cos(j.facing)
	var s: float = sin(j.facing)
	return j.position + Vector3(local.x * c + local.z * s, local.y, -local.x * s + local.z * c)


func test_first_and_last_segments_follow_gland_axis() -> void:
	var o: TerrainOutput = _viable()
	expect(o != null, "no viable seed")
	if o == null:
		return
	for l: NetworkLine in o.network.lines:
		var pl: PackedVector3Array = l.polyline
		var ends: Array = _ends(o.network, l)
		var a: NetworkJunction = ends[0][0]
		var ga: int = ends[0][1]
		var ha: float = GlandTable.axis_of(a.size, ga) + a.facing
		var d0: Vector2 = (_plan(pl[1]) - _plan(pl[0])).normalized()
		expect(rad_to_deg(d0.angle_to(Vector2(sin(ha), cos(ha)))) < 1.0, "line %d start off axis" % l.id)
		var b: NetworkJunction = ends[1][0]
		if b != null:
			var hb: float = GlandTable.axis_of(b.size, ends[1][1]) + b.facing
			var n: int = pl.size()
			var d1: Vector2 = (_plan(pl[n - 2]) - _plan(pl[n - 1])).normalized()
			expect(rad_to_deg(d1.angle_to(Vector2(sin(hb), cos(hb)))) < 1.0, "line %d end off axis" % l.id)


func test_ends_at_glands_and_route_between_exits() -> void:
	var o: TerrainOutput = _viable()
	expect(o != null, "no viable seed")
	if o == null:
		return
	var t: NetworkTuning = NetworkTuning.new()
	for l: NetworkLine in o.network.lines:
		var pl: PackedVector3Array = l.polyline
		var ends: Array = _ends(o.network, l)
		var a: NetworkJunction = ends[0][0]
		expect(pl[0].distance_to(_world_gland(a, ends[0][1])) < 0.0001, "line %d start not at gland" % l.id)
		var ea: Vector2 = NetworkStage.gland_exit_point(a, ends[0][1], t, l.gauge)
		var found_a: bool = false
		for p: Vector3 in pl:
			if _plan(p).distance_to(ea) < 0.001:
				found_a = true
		expect(found_a, "line %d route does not start at the gland exit" % l.id)
		var b: NetworkJunction = ends[1][0]
		if b != null:
			expect(pl[pl.size() - 1].distance_to(_world_gland(b, ends[1][1])) < 0.0001, "line %d end not at gland" % l.id)
			var eb: Vector2 = NetworkStage.gland_exit_point(b, ends[1][1], t, l.gauge)
			var found_b: bool = false
			for p: Vector3 in pl:
				if _plan(p).distance_to(eb) < 0.001:
					found_b = true
			expect(found_b, "line %d route does not end at the gland exit" % l.id)


func test_curvature_and_drape_bounds_at_both_ends() -> void:
	var o: TerrainOutput = _viable()
	expect(o != null, "no viable seed")
	if o == null:
		return
	var t: NetworkTuning = NetworkTuning.new()
	for l: NetworkLine in o.network.lines:
		# Each lead bends no tighter than its own cable allows (a hub cable's 4 m, not the tuning's 3 m).
		var limit: float = 1.0 / NetworkStage.lead_radius(t, l.gauge)
		var pl: PackedVector3Array = l.polyline
		var ends: Array = _ends(o.network, l)
		var a: NetworkJunction = ends[0][0]
		var ea: Vector2 = NetworkStage.gland_exit_point(a, ends[0][1], t, l.gauge)
		var ia: int = 0
		while _plan(pl[ia]).distance_to(ea) > 0.001:
			ia += 1
		# Curvature along the lead and through the join with the route.
		for k: int in range(1, ia + 2):
			expect(GlandLead.curvature_at(_plan(pl[k - 1]), _plan(pl[k]), _plan(pl[k + 1])) <= limit * 1.5 + 0.0001, "line %d start curvature at %d" % [l.id, k])
		# Drape: heights fall from the gland and sit on the terrain by the drape distance.
		var run: float = 0.0
		for k: int in range(1, ia + 1):
			run += _plan(pl[k - 1]).distance_to(_plan(pl[k]))
			expect(pl[k].y <= pl[k - 1].y + 0.0001 or pl[k].y <= o.height.sample(pl[k].x, pl[k].z) + 0.0001, "line %d start rose at %d" % [l.id, k])
			if run >= t.drape_distance_m:
				expect_near(pl[k].y, o.height.sample(pl[k].x, pl[k].z), 0.001)
		var b: NetworkJunction = ends[1][0]
		if b != null:
			var eb: Vector2 = NetworkStage.gland_exit_point(b, ends[1][1], t, l.gauge)
			var ib: int = pl.size() - 1
			while _plan(pl[ib]).distance_to(eb) > 0.001:
				ib -= 1
			for k: int in range(ib - 1, pl.size() - 1):
				expect(GlandLead.curvature_at(_plan(pl[k - 1]), _plan(pl[k]), _plan(pl[k + 1])) <= limit * 1.5 + 0.0001, "line %d end curvature at %d" % [l.id, k])
			run = 0.0
			for k: int in range(pl.size() - 2, ib - 1, -1):
				run += _plan(pl[k + 1]).distance_to(_plan(pl[k]))
				if run >= t.drape_distance_m:
					expect_near(pl[k].y, o.height.sample(pl[k].x, pl[k].z), 0.001)


func test_a_lead_bends_no_tighter_than_its_own_cable() -> void:
	var t: NetworkTuning = NetworkTuning.new()
	expect_near(NetworkStage.lead_radius(t, 0), t.min_bend_radius_m, 1.0e-6, "no gauge: the tuning's")
	for g: int in [1, 2, 3]:
		expect_near(NetworkStage.lead_radius(t, g), maxf(t.min_bend_radius_m, CableGauges.bend_radius_for(g)), 1.0e-6)
	expect(NetworkStage.lead_radius(t, 3) > t.min_bend_radius_m, "a hub cable needs more room than the tuning's floor")


func test_deterministic_digest() -> void:
	var o: TerrainOutput = _viable()
	expect(o != null, "no viable seed")
	if o == null:
		return
	var first: String = o.network.digest()
	_cache.clear()
	var again: TerrainOutput = _viable()
	expect_eq(first, again.network.digest(), "digest differs between runs")
