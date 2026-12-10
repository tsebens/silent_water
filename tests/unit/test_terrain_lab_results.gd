extends TestCase
## Terrain Lab results model: stage rows (time, fresh or stale), gate verdicts with reasons, placement rows with
## the inside flag and attractor distances, and the log in order, from a small synthetic output.


func _out() -> TerrainOutput:
	var o: TerrainOutput = TerrainOutput.new()
	o.height = TerrainGrid.create(5, 4, 10.0)
	var cliff: TerrainGrid = TerrainGrid.create(5, 4, 10.0, INF)
	var vent: TerrainGrid = TerrainGrid.create(5, 4, 10.0, INF)
	for j: int in 4:
		for i: int in 5:
			cliff.set_cell(i, j, 40.0 * i)
	o.features = {&"cliff": cliff, &"vent": vent}
	o.territory.resize(20)
	o.territory.fill(0)
	o.territory[o.height.index(4, 2)] = 1
	o.early_verdict = TerrainEarlyGate.Verdict.new()
	o.late_verdict = TerrainLateGate.Verdict.new()
	o.late_verdict.ok = false
	o.late_verdict.volume_share = 0.19
	o.late_verdict.area_share = 0.35
	o.late_verdict.flood_level = -60.0
	o.late_verdict.reasons = PackedStringArray(["too few inside", "outlier"])
	for spec: Array in [[&"in", 20.0, -50.0], [&"out", -20.0, -80.0]]:
		var p: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
		p.id = spec[0] as StringName
		p.x = spec[1] as float
		p.z = 0.0
		p.y = spec[2] as float
		o.placements[p.id] = p
	o.log = PackedStringArray(["first", "second", "third"])
	return o


func _stations() -> StationList:
	var l: StationList = StationList.new()
	for id: StringName in [&"in", &"out"]:
		var e: StationEntry = StationEntry.new()
		e.id = id
		e.depth_band = Vector2(-100.0, -40.0)
		var a: FeatureAttractor = FeatureAttractor.new()
		a.feature = &"cliff"
		e.attractors = [a]
		l.stations.append(e)
	return l


func test_stage_rows_carry_time_and_state() -> void:
	var status: Array[Dictionary] = [{"stage": &"landforms", "ms": 12, "state": "fresh"}, {"stage": &"erosion", "ms": -1, "state": "stale"}]
	var rows: Array[Dictionary] = TerrainLabResultsModel.stage_rows(status, false)
	expect_eq(rows[0]["ms"], 12)
	expect_eq(rows[0]["state"], "fresh")
	expect_eq(rows[1]["state"], "stale", "a stage that has not run is stale")


func test_stale_output_marks_every_stage_stale() -> void:
	var status: Array[Dictionary] = [{"stage": &"landforms", "ms": 12, "state": "fresh"}, {"stage": &"erosion", "ms": 5, "state": "fresh"}]
	for r: Dictionary in TerrainLabResultsModel.stage_rows(status, true):
		expect_eq(r["state"], "stale")


func test_gates_show_verdicts_and_a_failed_late_gate_shows_reasons() -> void:
	var rows: Array[Dictionary] = TerrainLabResultsModel.gate_rows(_out())
	expect_eq(rows[0]["state"], "passed")
	expect_eq(rows[1]["state"], "failed")
	expect_eq(rows[1]["reasons"], PackedStringArray(["too few inside", "outlier"]))
	var none: Array[Dictionary] = TerrainLabResultsModel.gate_rows(null)
	expect_eq(none[0]["state"], "not run")


func test_placement_rows_flag_territory_and_measure_attractors() -> void:
	var rows: Array[Dictionary] = TerrainLabResultsModel.placement_rows(_out(), _stations())
	expect_eq(rows.size(), 2)
	expect_eq(rows[0]["station"], &"in")
	expect_eq(rows[0]["inside"], true)
	expect_eq(rows[0]["depth"], 50.0)
	expect_eq(rows[0]["band"], Vector2(-100.0, -40.0))
	expect_eq(rows[0]["distances"], {&"cliff": 160.0})
	expect_eq(rows[1]["inside"], false)
	expect_eq(rows[1]["distances"], {&"cliff": 0.0})


func test_log_lines_keep_their_order_in_the_text() -> void:
	var text: String = TerrainLabResultsModel.describe([], false, _out(), _stations())
	expect(text.find("first") < text.find("second") and text.find("second") < text.find("third"), "log order")
	expect(text.contains("too few inside"), "failed gate reasons are listed")


func test_the_territory_pool_shares_are_exposed_and_described() -> void:
	var ts: Dictionary = TerrainLabResultsModel.territory_stats(_out())
	expect_eq(ts["volume_share"], 0.19)
	expect_eq(ts["area_share"], 0.35)
	expect(TerrainLabResultsModel.territory_stats(null).is_empty(), "nothing before the late gate")
	var text: String = TerrainLabResultsModel.describe([], false, _out(), _stations())
	expect(text.contains("pool 19.0% of the map's water, 35.0% of its area"), text)


func test_network_section_counts_junctions_lines_and_dead_spots() -> void:
	var o: TerrainOutput = _out()
	expect(TerrainLabResultsModel.network_stats(o).is_empty(), "no network, no section")
	var rec: NetworkRecord = NetworkRecord.new()
	var hub: NetworkJunction = NetworkJunction.new()
	hub.size = NetworkJunction.Size.HUB
	hub.line_ids = PackedInt32Array([0, 1])
	hub.breaker_states = PackedInt32Array([NetworkJunction.BreakerState.CLOSED, NetworkJunction.BreakerState.TRIPPED])
	rec.junctions.append(hub)
	var a: NetworkLine = NetworkLine.new()
	a.gauge = 3
	a.polyline = PackedVector3Array([Vector3(0.0, 0.0, 0.0), Vector3(30.0, 0.0, 0.0), Vector3(40.0, 10.0, 0.0)])
	a.markers = PackedVector3Array([Vector3(20.0, 0.0, 0.0)])
	var b: NetworkLine = NetworkLine.new()
	b.id = 1
	b.gauge = 1
	b.live = false
	b.break_at_m = 2.0
	b.polyline = PackedVector3Array([Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, 10.0)])
	rec.lines.append_array([a, b])
	var s: NetworkSource = NetworkSource.new()
	s.strength = 450.0
	rec.sources.append(s)
	o.network = rec
	var st: Dictionary = TerrainLabResultsModel.network_stats(o)
	expect_eq(st["junctions"], PackedInt32Array([0, 0, 1, 0]))
	expect_eq(st["lines"], PackedInt32Array([1, 0, 1]))
	expect_near((st["length_m"] as PackedFloat32Array)[0], 10.0, 0.001)
	expect_eq(st["dead"], 1)
	expect_eq(st["breaks"], 1)
	expect_eq(st["faulted_breakers"], 1)
	expect_eq(st["markers"], 1)
	expect_near(st["steepest_deg"] as float, 45.0, 0.01, "the 10 m that climbs 10 m")
	var text: String = TerrainLabResultsModel.describe([], false, o, _stations())
	expect(text.contains("Network") and text.contains("hub lines: 1") and text.contains("source: external, 450 A"), text)
