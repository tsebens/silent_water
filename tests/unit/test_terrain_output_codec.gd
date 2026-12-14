extends TestCase
## TerrainOutputCodec: lossless round trip, full field coverage, and null for bad buffers.

static var _viable: TerrainOutput = null
static var _bare: TerrainOutput = null
static var _rejected: TerrainOutput = null


## A small map with three loose stations (as test_network_stage): viable on most seeds.
func _gen(seed_value: int, with_network: bool, relax: bool) -> TerrainOutput:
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
	if relax:
		rules.gate.min_station_share = 0.0
		rules.gate.min_spread = 0.2
		rules.gate.candidate_edge_margin_m = 80.0
		rules.gate.min_separation_m = 150.0
	else:
		# Impossible: the early gate rejects it.
		rules.gate.candidate_edge_margin_m = 5000.0
	return TerrainGenerator.generate(preset, stations, rules, seed_value, null, with_network)


func _viable_output() -> TerrainOutput:
	if _viable == null:
		for sd: int in range(1, 12):
			var o: TerrainOutput = _gen(sd, true, true)
			if o.ok and o.network != null:
				_viable = o
				_bare = _gen(sd, false, true)
				break
	return _viable


func _rejected_output() -> TerrainOutput:
	if _rejected == null:
		_rejected = _gen(1, true, false)
	return _rejected


func _same_grid(a: TerrainGrid, b: TerrainGrid, what: String) -> void:
	if a == null or b == null:
		expect(a == b, "%s null-ness" % what)
		return
	expect(a.nx == b.nx and a.nz == b.nz and a.cell_m == b.cell_m and a.data == b.data, "%s grid" % what)


## Field by field; timings are not compared.
func _same(a: TerrainOutput, b: TerrainOutput) -> void:
	expect_eq(a.ok, b.ok, "ok")
	expect_eq(a.stopped_at, b.stopped_at, "stopped_at")
	expect_eq(a.seed_value, b.seed_value, "seed")
	expect_eq(a.reasons, b.reasons, "reasons")
	_same_grid(a.height, b.height, "height")
	_same_grid(a.sediment, b.sediment, "sediment")
	_same_grid(a.accumulation, b.accumulation, "accumulation")
	expect_eq(a.features.keys().size(), b.features.keys().size(), "feature count")
	for k: Variant in a.features:
		expect(b.features.has(k), "feature %s" % str(k))
		if b.features.has(k):
			_same_grid(a.features[k], b.features[k], "feature %s" % str(k))
	expect_eq(a.vents, b.vents, "vents")
	expect_eq(a.landform_classes, b.landform_classes, "landform classes")
	expect_eq(a.biome_map == null, b.biome_map == null, "biome map null-ness")
	if a.biome_map != null and b.biome_map != null:
		expect_eq(a.biome_map.ids, b.biome_map.ids, "biome ids")
		expect_eq(a.biome_map.weights, b.biome_map.weights, "biome weights")
		expect_eq(a.biome_map.nx, b.biome_map.nx, "biome nx")
		expect_eq(a.biome_map.nz, b.biome_map.nz, "biome nz")
		expect_eq(a.biome_map.log, b.biome_map.log, "biome log")
		expect_eq(a.biome_map.elapsed_ms, b.biome_map.elapsed_ms, "biome elapsed")
	expect_eq(a.start, b.start, "start")
	expect_eq(a.apex_seed, b.apex_seed, "apex seed")
	expect_eq(a.territory, b.territory, "territory")
	expect_eq(a.territory_cells, b.territory_cells, "territory cells")
	expect_eq(a.placements.size(), b.placements.size(), "placement count")
	for k: Variant in a.placements:
		var pa: TerrainPlacement.Placed = a.placements[k]
		var pb: TerrainPlacement.Placed = b.placements.get(k)
		expect(pb != null, "placement %s" % str(k))
		if pb != null:
			expect(pa.id == pb.id and pa.x == pb.x and pa.z == pb.z and pa.y == pb.y
					and pa.footprint_m == pb.footprint_m and pa.cell == pb.cell, "placement %s fields" % str(k))
	expect_eq(a.pad_levels, b.pad_levels, "pad levels")
	expect_eq(a.network == null, b.network == null, "network null-ness")
	if a.network != null and b.network != null:
		expect_eq(a.network.digest(), b.network.digest(), "network digest")
		expect_eq(a.network.site_junctions, b.network.site_junctions, "site junctions")
		expect_eq(a.network.bindings.size(), b.network.bindings.size(), "bindings")
	expect_eq(a.uncut_cells, b.uncut_cells, "the cells the cut lowered")
	expect_eq(a.uncut_heights, b.uncut_heights, "their heights before it")
	expect_eq(a.formations.size(), b.formations.size(), "formation count")
	for i: int in mini(a.formations.size(), b.formations.size()):
		var fa: RockFormations.Formation = a.formations[i]
		var fb: RockFormations.Formation = b.formations[i]
		expect(fa.index == fb.index and fa.seed_value == fb.seed_value and fa.kind == fb.kind
				and fa.closed == fb.closed and fa.step_m == fb.step_m and fa.line == fb.line
				and fa.tangent == fb.tangent and fa.normal == fb.normal and fa.top == fb.top and fa.foot == fb.foot
				and fa.foot_v == fb.foot_v, "formation %d" % i)
		var ca: RockCut.Profile = fa.cut
		var cb: RockCut.Profile = fb.cut
		expect_eq(ca == null, cb == null, "formation %d cut null-ness" % i)
		if ca != null and cb != null:
			expect(ca.closed == cb.closed and ca.step_m == cb.step_m and ca.line == cb.line and ca.tangent == cb.tangent
					and ca.normal == cb.normal and ca.base == cb.base and ca.wall == cb.wall and ca.foot == cb.foot
					and ca.yq == cb.yq and ca.top == cb.top and ca.foot_v == cb.foot_v and ca.w == cb.w
					and ca.foot_min == cb.foot_min and ca.tanb == cb.tanb, "formation %d cut" % i)
	expect_eq(a.early_verdict == null, b.early_verdict == null, "early verdict null-ness")
	if a.early_verdict != null and b.early_verdict != null:
		var ea: TerrainEarlyGate.Verdict = a.early_verdict
		var eb: TerrainEarlyGate.Verdict = b.early_verdict
		expect(ea.ok == eb.ok and ea.reasons == eb.reasons and ea.counts == eb.counts and ea.log == eb.log
				and ea.elapsed_ms == eb.elapsed_ms, "early verdict")
	expect_eq(a.late_verdict == null, b.late_verdict == null, "late verdict null-ness")
	if a.late_verdict != null and b.late_verdict != null:
		var la: TerrainLateGate.Verdict = a.late_verdict
		var lb: TerrainLateGate.Verdict = b.late_verdict
		expect(la.ok == lb.ok and la.reasons == lb.reasons and la.inside_count == lb.inside_count
				and la.share == lb.share and la.spread_x == lb.spread_x and la.spread_z == lb.spread_z
				and la.min_pair == lb.min_pair and la.max_nearest == lb.max_nearest
				and la.start_inside == lb.start_inside and la.volume_share == lb.volume_share
				and la.area_share == lb.area_share and la.flood_level == lb.flood_level and la.log == lb.log,
				"late verdict")
	expect_eq(a.log, b.log, "log")


func test_round_trip_viable_with_network() -> void:
	var o: TerrainOutput = _viable_output()
	expect(o != null and o.network != null, "a viable seed with a network exists")
	if o == null:
		return
	var back: TerrainOutput = TerrainOutputCodec.decode(TerrainOutputCodec.encode(o))
	expect(back != null, "decodes")
	if back != null:
		_same(o, back)
		expect_eq(back.timings_ms, o.timings_ms, "timings are stored too")


func test_round_trip_without_network() -> void:
	_viable_output()
	expect(_bare != null and _bare.network == null, "a run without the network")
	var back: TerrainOutput = TerrainOutputCodec.decode(TerrainOutputCodec.encode(_bare))
	expect(back != null, "decodes")
	if back != null:
		_same(_bare, back)


func test_round_trip_gate_rejected() -> void:
	var o: TerrainOutput = _rejected_output()
	expect(not o.ok, "the output is gate-rejected")
	var back: TerrainOutput = TerrainOutputCodec.decode(TerrainOutputCodec.encode(o))
	expect(back != null, "decodes")
	if back != null:
		_same(o, back)


func test_every_field_is_covered() -> void:
	var script: Script = TerrainOutput
	var found: PackedStringArray = PackedStringArray()
	for p: Dictionary in script.get_script_property_list():
		if (p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			found.append(p["name"])
	expect(found.size() > 0, "the property list is readable")
	for name: String in found:
		expect(TerrainOutputCodec.FIELDS.has(name), "TerrainOutput.%s has no codec entry" % name)
	for name: String in TerrainOutputCodec.FIELDS:
		expect(found.has(name), "codec lists %s, which TerrainOutput no longer has" % name)


func test_bad_buffers_decode_to_null() -> void:
	var bytes: PackedByteArray = TerrainOutputCodec.encode(_rejected_output())
	expect(TerrainOutputCodec.decode(PackedByteArray()) == null, "empty")
	for cut: int in [1, 10, 43, 44, bytes.size() / 2, bytes.size() - 1]:
		expect(TerrainOutputCodec.decode(bytes.slice(0, cut)) == null, "truncated at %d" % cut)
	var longer: PackedByteArray = bytes.duplicate()
	longer.append(0)
	expect(TerrainOutputCodec.decode(longer) == null, "trailing byte")
	for at: int in [0, 5, 9, 20, 44, bytes.size() / 2, bytes.size() - 1]:
		var flipped: PackedByteArray = bytes.duplicate()
		flipped[at] = flipped[at] ^ 0x10
		expect(TerrainOutputCodec.decode(flipped) == null, "bit flipped at %d" % at)
	var wrong: PackedByteArray = bytes.duplicate()
	wrong[4] = wrong[4] + 1
	expect(TerrainOutputCodec.decode(wrong) == null, "wrong version")
