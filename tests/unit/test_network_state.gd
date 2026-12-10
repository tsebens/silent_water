extends TestCase
## Network state: sources, dead spots, work binding.

const N: int = 101


func _sites(seed_value: int, count: int) -> Array[TerrainPlacement.Placed]:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var out: Array[TerrainPlacement.Placed] = []
	for k: int in range(count):
		var s: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
		s.id = StringName("site_%d" % k)
		s.x = rng.randf_range(-400.0, 400.0)
		s.z = rng.randf_range(-400.0, 400.0)
		s.y = -100.0
		out.append(s)
	return out


func _layout(seed_value: int, sites: Array[TerrainPlacement.Placed]) -> JunctionLayout.Result:
	var g: TerrainGrid = TerrainGrid.create(N, N, 10.0, -100.0)
	return JunctionLayout.layout(sites, g, NetworkTuning.new(), seed_value)


func _run(seed_value: int, fraction: float, reqs: Array[WorkBinder.Request] = [],
		needed: Array[StringName] = [], plants: Dictionary = {}) -> Array:
	var sites: Array[TerrainPlacement.Placed] = _sites(seed_value, 16)
	var lay: JunctionLayout.Result = _layout(seed_value, sites)
	var t: NetworkTuning = NetworkTuning.new()
	t.dead_line_fraction = fraction
	var st: NetworkState.Result = NetworkState.apply(lay, sites, plants, reqs, needed, t, seed_value)
	return [lay, st]


func _dead_count(rec: NetworkRecord) -> int:
	var n: int = 0
	for l: NetworkLine in rec.lines:
		if not l.live:
			n += 1
	return n


func test_dead_fraction_honoured() -> void:
	for sd: int in [1, 2, 3, 4]:
		for f: float in [0.1, 0.25, 0.5]:
			var r: Array = _run(sd, f)
			var rec: NetworkRecord = r[0].record
			expect_eq(_dead_count(rec), roundi(f * rec.lines.size()), "seed %d fraction %s" % [sd, f])


func test_dead_lines_carry_break_or_faulty_breaker() -> void:
	var r: Array = _run(5, 0.4)
	var rec: NetworkRecord = r[0].record
	for l: NetworkLine in rec.lines:
		if l.live:
			expect(not l.has_break(), "live line %d has a break" % l.id)
			continue
		var faulty: bool = false
		for jid: int in [l.from_junction, l.to_junction]:
			if jid >= 0 and rec.junction(jid).breaker_for(l.id) != NetworkJunction.BreakerState.CLOSED:
				faulty = true
		expect(l.has_break() or faulty, "dead line %d has no cause" % l.id)
		expect(not (l.has_break() and faulty), "dead line %d has two causes" % l.id)


func test_dead_spots_without_work_and_none_at_zero() -> void:
	expect(_dead_count(_run(6, 0.2)[0].record) > 0)
	var rec: NetworkRecord = _run(6, 0.0)[0].record
	expect_eq(_dead_count(rec), 0)
	for j: NetworkJunction in rec.junctions:
		for b: int in j.breaker_states:
			expect_eq(b, NetworkJunction.BreakerState.CLOSED)


func test_plant_sources() -> void:
	var r: Array = _run(7, 0.0, [], [], {&"site_3": &"reactor", &"site_5": &"generator", &"nope": &"reactor"})
	var rec: NetworkRecord = r[0].record
	var t: NetworkTuning = NetworkTuning.new()
	var plant_sources: int = 0
	for s: NetworkSource in rec.sources:
		# External trunks and the layout's standalone plants (#2362) are not site plants.
		if s.kind == &"external" or r[0].plant_ids.has(s.junction_id):
			continue
		plant_sources += 1
		var range_v: Vector2 = t.strength_range(s.kind)
		expect(s.strength >= range_v.x and s.strength <= range_v.y)
		expect_eq(s.junction_id, r[0].site_junction[&"site_3" if s.kind == &"reactor" else &"site_5"])
	expect_eq(plant_sources, 2)


func test_every_item_bound_to_real_target() -> void:
	var reqs: Array[WorkBinder.Request] = [
		WorkBinder.Request.make(&"w1", NetworkBinding.Kind.SPLICE_BREAK),
		WorkBinder.Request.make(&"w2", NetworkBinding.Kind.RESET_BREAKER),
		WorkBinder.Request.make(&"w3", NetworkBinding.Kind.REPLACE_BREAKER),
	]
	var r: Array = _run(8, 0.0, reqs, [&"site_0"])
	var rec: NetworkRecord = r[0].record
	expect_eq(rec.bindings.size(), 3)
	var seen: Dictionary = {}
	for b: NetworkBinding in rec.bindings:
		var l: NetworkLine = rec.line(b.line_id)
		expect(l != null, "no line for %s" % b.work_id)
		expect(not l.live)
		expect(not seen.has(b.line_id), "line reused")
		seen[b.line_id] = true
		if b.kind == NetworkBinding.Kind.SPLICE_BREAK:
			expect(l.has_break())
		else:
			var want: int = NetworkJunction.BreakerState.TRIPPED if b.kind == NetworkBinding.Kind.RESET_BREAKER \
					else NetworkJunction.BreakerState.BLOWN
			expect_eq(rec.junction(b.junction_id).breaker_for(b.line_id), want)


func test_binding_prefers_cutting_off_needed_site() -> void:
	for sd: int in [1, 2, 3, 4, 5]:
		var base: Array = _run(sd, 0.0, [], [], {})
		var sid: StringName = &"site_2"
		var reqs: Array[WorkBinder.Request] = [WorkBinder.Request.make(&"w", NetworkBinding.Kind.SPLICE_BREAK)]
		var r: Array = _run(sd, 0.0, reqs, [sid])
		var st: NetworkState.Result = r[1]
		var lay: JunctionLayout.Result = r[0]
		expect(base[1].is_site_powered(base[0], sid), "seed %d: base network does not power the site" % sd)
		# A single line can cut the site off only where the site has no redundant path.
		var cuttable: bool = false
		var brec: NetworkRecord = base[0].record
		var jid: int = base[0].site_junction[sid]
		for l: NetworkLine in brec.lines:
			if not NetworkState.powered_junctions(brec, l.id).has(jid):
				cuttable = true
		if cuttable:
			expect(not st.is_site_powered(lay, sid), "seed %d: bound line does not cut off the needed site" % sd)


func test_deterministic() -> void:
	var reqs: Array[WorkBinder.Request] = [WorkBinder.Request.make(&"w", NetworkBinding.Kind.RESET_BREAKER)]
	var a: String = _run(9, 0.2, reqs, [&"site_1"], {&"site_4": &"generator"})[0].record.digest()
	var b: String = _run(9, 0.2, reqs, [&"site_1"], {&"site_4": &"generator"})[0].record.digest()
	expect_eq(a, b)
	expect(a != _run(10, 0.2, reqs, [&"site_1"], {&"site_4": &"generator"})[0].record.digest())
