extends TestCase
## Lines run gland to gland: a lead out of each gland onto a route searched between the gland exits (M5.59), joining
## it where it can without a loop (#2309).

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


## Total plan turning (radians) of [param pl] over its first [param dist] m, from its end if [param from_end].
func _turning(pl: PackedVector3Array, dist: float, from_end: bool) -> float:
	var n: int = pl.size()
	var total: float = 0.0
	var run: float = 0.0
	var prev: Vector2 = Vector2.ZERO
	for k: int in range(1, n):
		var p: Vector2 = _plan(pl[n - k] if from_end else pl[k - 1])
		var q: Vector2 = _plan(pl[n - 1 - k] if from_end else pl[k])
		run += p.distance_to(q)
		if run > dist:
			break
		var d: Vector2 = q - p
		if d.length() < 0.001:
			continue
		if prev != Vector2.ZERO:
			total += absf(prev.angle_to(d))
		prev = d
	return total


func test_ends_at_glands_and_never_loops_onto_the_route() -> void:
	var o: TerrainOutput = _viable()
	expect(o != null, "no viable seed")
	if o == null:
		return
	var reach: float = NetworkStage.JOIN_REACH_M + 10.0
	for l: NetworkLine in o.network.lines:
		var pl: PackedVector3Array = l.polyline
		var ends: Array = _ends(o.network, l)
		var a: NetworkJunction = ends[0][0]
		expect(pl[0].distance_to(_world_gland(a, ends[0][1])) < 0.0001, "line %d start not at gland" % l.id)
		# A lead may turn round to meet its route, but never through a full loop (#2309).
		expect(_turning(pl, reach, false) < deg_to_rad(270.0), "line %d loops at its start" % l.id)
		var b: NetworkJunction = ends[1][0]
		if b != null:
			expect(pl[pl.size() - 1].distance_to(_world_gland(b, ends[1][1])) < 0.0001, "line %d end not at gland" % l.id)
			expect(_turning(pl, reach, true) < deg_to_rad(270.0), "line %d loops at its end" % l.id)


func test_a_lead_joins_a_route_that_turns_hard_without_a_loop() -> void:
	# A route that heads off at right angles just past the exit point: the lead meets it farther on, in one bend.
	var t: NetworkTuning = NetworkTuning.new()
	var heights: TerrainGrid = TerrainGrid.create(41, 41, 10.0, -100.0)
	var tip: Vector3 = Vector3(0.0, -99.5, 0.0)
	var axis: Vector2 = Vector2(0.0, 1.0)
	var route: PackedVector3Array = PackedVector3Array()
	route.append(Vector3(0.0, -100.0, t.gland_exit_m + 3.0))
	for k: int in range(1, 12):
		route.append(Vector3(3.0 * k, -100.0, t.gland_exit_m + 3.0))
	var got: Array = NetworkStage._join(route, false, tip, axis, heights, t, 3.0)
	var lead: PackedVector3Array = got[0]
	expect(int(got[1]) > 0, "the lead joins past the route's first point")
	expect(NetworkStage._turning(lead) < PI / 2.0 + 0.3, "lead turns %.0f deg" % rad_to_deg(NetworkStage._turning(lead)))
	expect(NetworkStage._turning(got[2] as PackedVector3Array) > PI, "joining at the first point would loop")
	var end: Vector3 = lead[lead.size() - 1]
	expect_near(end.distance_to(route[int(got[1])]), 0.0, 0.01)


func test_curvature_and_drape_bounds_at_both_ends() -> void:
	var o: TerrainOutput = _viable()
	expect(o != null, "no viable seed")
	if o == null:
		return
	var t: NetworkTuning = NetworkTuning.new()
	for l: NetworkLine in o.network.lines:
		# Each lead bends no tighter than its own cable allows (a hub cable's 4 m, not the tuning's 3 m), over the
		# stretch every lead covers: its run out of the gland and one bend radius on.
		var radius: float = NetworkStage.lead_radius(t, l.gauge)
		var limit: float = 1.0 / radius
		var span: float = t.gland_exit_m + radius
		var ends: Array = _ends(o.network, l)
		var sides: Array[bool] = [false]
		if ends[1][0] != null:
			sides.append(true)
		for from_end: bool in sides:
			var pl: PackedVector3Array = l.polyline.duplicate()
			if from_end:
				pl.reverse()
			var run: float = 0.0
			for k: int in range(1, pl.size() - 1):
				run += _plan(pl[k - 1]).distance_to(_plan(pl[k]))
				if run >= span:
					break
				expect(GlandLead.curvature_at(_plan(pl[k - 1]), _plan(pl[k]), _plan(pl[k + 1])) <= limit * 1.5 + 0.0001, "line %d curvature at %d" % [l.id, k])
			# Drape: heights fall from the gland and sit on the terrain by the drape distance.
			run = 0.0
			for k: int in range(1, pl.size()):
				run += _plan(pl[k - 1]).distance_to(_plan(pl[k]))
				if run > t.drape_distance_m + 5.0:
					break
				expect(pl[k].y <= pl[k - 1].y + 0.0001 or pl[k].y <= o.height.sample(pl[k].x, pl[k].z) + 0.0001, "line %d rose at %d" % [l.id, k])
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
