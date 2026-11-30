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
		expect(edge >= t.external_trunk_count.x and edge <= t.external_trunk_count.y, "edge trunks %d" % edge)
		expect_eq(res.record.sources.size(), edge)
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
