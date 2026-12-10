extends TestCase
## Junction topology: every site wired in, connected from the hub, tuned line counts, pads, determinism.

const N: int = 101


func _heights(rough: bool = false) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(N, N, 10.0, -100.0)
	if rough:
		for j: int in range(N):
			for i: int in range(N):
				g.set_cell(i, j, -100.0 + 12.0 * sin(i * 0.9) * cos(j * 0.7))
	return g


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


func _layout(seed_value: int, count: int = 14, rough: bool = false) -> JunctionLayout.Result:
	return JunctionLayout.layout(_sites(seed_value, count), _heights(rough), NetworkTuning.new(), seed_value)


func test_every_site_has_one_field_junction() -> void:
	for sd: int in [1, 2, 3, 4, 5]:
		var res: JunctionLayout.Result = _layout(sd)
		expect_eq(res.site_junction.size(), 14, "seed %d" % sd)
		for id: Variant in res.site_junction:
			var j: NetworkJunction = res.record.junction(res.site_junction[id])
			expect(j != null and j.size == NetworkJunction.Size.FIELD, "site %s not on a field junction" % id)


func test_graph_connected_from_hub() -> void:
	for sd: int in [1, 2, 3, 4, 5, 6]:
		var res: JunctionLayout.Result = _layout(sd, 6 + sd * 3)
		expect_eq(res.reachable_from_hub().size(), res.record.junctions.size(), "seed %d" % sd)


func test_line_counts_within_tuning() -> void:
	var t: NetworkTuning = NetworkTuning.new()
	for sd: int in [1, 2, 3, 4, 5, 6]:
		var res: JunctionLayout.Result = _layout(sd, 20)
		var hub: NetworkJunction = res.record.junction(res.hub_id)
		expect(hub.line_ids.size() >= t.hub_line_count.x and hub.line_ids.size() <= t.hub_line_count.y, "hub lines %d" % hub.line_ids.size())
		expect(res.trunk_ids.size() >= 1 and res.trunk_ids.size() <= t.trunk_junction_count.y)
		for id: int in res.trunk_ids:
			expect(res.record.junction(id).line_ids.size() >= t.trunk_min_lines, "trunk %d has %d lines" % [id, res.record.junction(id).line_ids.size()])
		var edge: int = 0
		for l: NetworkLine in res.record.lines:
			if l.to_junction == -1:
				edge += 1
		# Each plant takes the place of one off-map trunk.
		var plants: int = res.plant_ids.size()
		expect(edge >= maxi(t.external_trunk_count.x - plants, 0) and edge <= maxi(t.external_trunk_count.y - plants, 0),
				"edge trunks %d with %d plants" % [edge, plants])
		expect_eq(res.record.sources.size(), edge + plants)
		var per_field: Dictionary = {}
		for id: Variant in res.site_junction:
			per_field[res.site_junction[id]] = per_field.get(res.site_junction[id], 0) + 1
		for k: Variant in per_field:
			expect(per_field[k] <= t.field_line_count)


func test_pads_clean_on_gentle_ground() -> void:
	var res: JunctionLayout.Result = _layout(3, 12)
	for j: NetworkJunction in res.record.junctions:
		expect(res.clean_pad[j.id], "junction %d pad not clean on flat ground" % j.id)
	for a: NetworkJunction in res.record.junctions:
		for b: NetworkJunction in res.record.junctions:
			if a.id < b.id:
				expect(a.position.distance_to(b.position) >= NetworkTuning.new().junction_min_separation_m - 0.01)


func test_never_refuses_on_rough_ground() -> void:
	var t: NetworkTuning = NetworkTuning.new()
	t.pad_relief_m = PackedFloat32Array([0.5, 0.5, 0.5])
	var res: JunctionLayout.Result = JunctionLayout.layout(_sites(9, 10), _heights(true), t, 9)
	expect_eq(res.site_junction.size(), 10)
	expect_eq(res.reachable_from_hub().size(), res.record.junctions.size())


func test_deterministic() -> void:
	expect_eq(_layout(7, 16, true).record.digest(), _layout(7, 16, true).record.digest())
	expect(_layout(7).record.digest() != _layout(8).record.digest())


func test_plant_wired_to_the_hub_with_a_reactor() -> void:
	var t: NetworkTuning = NetworkTuning.new()
	for sd: int in [1, 2, 3, 4, 5, 6]:
		var res: JunctionLayout.Result = _layout(sd, 14)
		expect_eq(res.plant_ids.size(), t.plant_count.x, "seed %d plants" % sd)
		for pid: int in res.plant_ids:
			var p: NetworkJunction = res.record.junction(pid)
			expect_eq(p.size, NetworkJunction.Size.PLANT)
			expect_eq(p.line_ids.size(), 1, "a plant has one line out")
			var l: NetworkLine = res.record.line(p.line_ids[0])
			expect(l.gauge == 3 and (l.to_junction == res.hub_id or l.from_junction == res.hub_id), "plant line goes to the hub")
			expect_eq(p.gland_ids[0], 0, "the hub line takes the plant's feed gland")
			var reactors: int = 0
			for s: NetworkSource in res.record.sources:
				if s.junction_id == pid:
					expect_eq(s.kind, &"reactor")
					var r: Vector2 = t.strength_range(&"reactor")
					expect(s.strength >= r.x and s.strength <= r.y)
					reactors += 1
			expect_eq(reactors, 1)
		# The hub's feed gland faces the plant.
		var hub: NetworkJunction = res.record.junction(res.hub_id)
		var first: NetworkLine = res.record.line(hub.line_ids[hub.gland_ids.find(0)])
		expect(first.from_junction == res.plant_ids[0] or first.to_junction == res.plant_ids[0], "seed %d hub feed" % sd)


func test_plant_keeps_clear_of_sites() -> void:
	var t: NetworkTuning = NetworkTuning.new()
	var sites: Array[TerrainPlacement.Placed] = []
	# Sites crowd the east half: the plant goes west.
	for k: int in range(10):
		var s: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
		s.id = StringName("site_%d" % k)
		s.x = 150.0 + 25.0 * k
		s.z = -200.0 + 45.0 * k
		s.y = -100.0
		sites.append(s)
	var res: JunctionLayout.Result = JunctionLayout.layout(sites, _heights(), t, 4)
	var p: NetworkJunction = res.record.junction(res.plant_ids[0])
	var hub: NetworkJunction = res.record.junction(res.hub_id)
	var d: float = Vector2(p.position.x - hub.position.x, p.position.z - hub.position.z).length()
	expect(d >= t.plant_distance_m.x - JunctionLayout.SEARCH_M and d <= t.plant_distance_m.y + JunctionLayout.SEARCH_M,
			"plant %.0f m from the hub" % d)
	expect(p.position.x < 0.0, "plant on the open side, x = %.0f" % p.position.x)
	for s: TerrainPlacement.Placed in sites:
		expect(Vector2(p.position.x, p.position.z).distance_to(Vector2(s.x, s.z)) >= t.plant_site_clearance_m,
				"plant clear of %s" % s.id)


func test_no_plants_keeps_external_trunks() -> void:
	var t: NetworkTuning = NetworkTuning.new()
	t.plant_count = Vector2i(0, 0)
	var res: JunctionLayout.Result = JunctionLayout.layout(_sites(2, 14), _heights(), t, 2)
	expect_eq(res.plant_ids.size(), 0)
	var edge: int = 0
	for l: NetworkLine in res.record.lines:
		if l.to_junction == -1:
			edge += 1
	expect(edge >= t.external_trunk_count.x, "edge trunks %d" % edge)
