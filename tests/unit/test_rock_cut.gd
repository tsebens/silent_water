extends TestCase
## RockCut (M36.3, #2411): the seabed cut back to the rock formations, on the macro grid and at the detail spacing.

const CELL_M: float = 10.0
static var _maps: Array = []


## A straight scarp along x at z = 0, 60 m high over about 20 m (as steep as the faces the carve was tuned on).
func _scarp() -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(48, 36, CELL_M)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			g.data[g.index(i, j)] = -100.0 - 60.0 * smoothstep(-10.0, 10.0, p.y)
	return g


## The scarp's one formation, with its cut, and the cut ground.
func _cut(g: TerrainGrid) -> Array:
	var found: RockFormations.Result = RockFormations.find(g, [], {}, {}, RockFormationRules.new(), 5)
	var res: RockCut.Result = RockCut.run(found.formations, g, RockFormationRules.new())
	for k: int in found.formations.size():
		found.formations[k].cut = res.profiles[k]
	return [found.formations, res]


func test_the_cut_only_lowers_and_lays_a_floor_at_the_foot() -> void:
	var g: TerrainGrid = _scarp()
	var got: Array = _cut(g)
	var fms: Array[RockFormations.Formation] = got[0] as Array[RockFormations.Formation]
	expect_eq(fms.size(), 1, "one face")
	if fms.is_empty():
		return
	var cut: TerrainGrid = (got[1] as RockCut.Result).height
	var raised: int = 0
	var lowered: int = 0
	for k: int in g.data.size():
		raised += 1 if cut.data[k] > g.data[k] + 1.0e-4 else 0
		lowered += 1 if cut.data[k] < g.data[k] - 0.5 else 0
	expect_eq(raised, 0, "nothing is raised")
	expect(lowered > 20, "the face is cut back: %d cells lowered" % lowered)
	expect(g.data == _scarp().data, "the ground passed in is left as it was")
	var p: RockCut.Profile = fms[0].cut
	var mid: int = p.size() / 2
	var foot_y: float = p.base[mid] + p.foot[mid]
	var face_v: float = p.wall[mid] - p.tanb * (p.foot[mid] - p.foot_min)
	var at: Callable = func(v: float) -> float:
		var q: Vector2 = p.line[mid] + p.normal[mid] * v
		return cut.sample(q.x, q.y)
	var nat: Callable = func(v: float) -> float:
		var q: Vector2 = p.line[mid] + p.normal[mid] * v
		return g.sample(q.x, q.y)
	# Out in front the floor lies at the foot, a little above it against the rock.
	for dv: float in [2.0, 6.0, 10.0]:
		var y: float = at.call(face_v + dv) as float
		expect(y <= foot_y + RockCut.APRON_M + 1.0, "%.0f m out in front, the floor is at the foot: %.1f against %.1f" % [dv, y, foot_y])
	# Well behind the top's front, and far out in front, the ground is as it was.
	expect_near(at.call(-80.0) as float, nat.call(-80.0) as float, 0.05, "well behind the top, the ground stays")
	expect_near(at.call(85.0) as float, nat.call(85.0) as float, 0.05, "far out in front, the ground stays")


## A trench along x: walls at z = 0 (facing +z) and z = 40 (facing -z), a narrow floor between that rises 15 m
## towards the second wall, so that wall's foot lies well above the first's.
func _trench() -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(48, 40, CELL_M)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			var sb: float = smoothstep(30.0, 50.0, p.y)
			g.data[g.index(i, j)] = -100.0 - 60.0 * smoothstep(-10.0, 10.0, p.y) + 60.0 * sb \
					+ 15.0 * clampf((p.y - 5.0) / 30.0, 0.0, 1.0) * (1.0 - sb)
	return g


func test_each_wall_of_a_trench_keeps_its_own_cut() -> void:
	var g: TerrainGrid = _trench()
	var got: Array = _cut(g)
	var fms: Array[RockFormations.Formation] = got[0] as Array[RockFormations.Formation]
	expect_eq(fms.size(), 2, "both walls are found")
	if fms.size() != 2:
		return
	var both: RockCut.Field = RockCut.Field.make(fms)
	var cut: TerrainGrid = (got[1] as RockCut.Result).height
	var checked: int = 0
	var bad: int = 0
	for k: int in 2:
		var own: RockCut.Field = RockCut.Field.from_profiles([fms[k].cut] as Array[RockCut.Profile])
		var other: RockCut.Profile = fms[1 - k].cut
		var mine: RockCut.Profile = fms[k].cut
		for j: int in g.nz:
			for i: int in range(10, g.nx - 10):
				var w: Vector2 = g.cell_to_world(i, j)
				var d_mine: float = _dist(mine, w)
				if d_mine > 40.0 or _dist(other, w) < d_mine + 16.0:
					continue
				checked += 1
				var alone: float = own.height_at(w.x, w.y, g.data[g.index(i, j)])
				if both.height_at(w.x, w.y, g.data[g.index(i, j)]) < alone - 0.5 or cut.data[g.index(i, j)] < alone - 0.5:
					bad += 1
	expect(checked > 50, "points well nearer one wall: %d" % checked)
	expect_eq(bad, 0, "where one wall is well nearer, the far wall's cut does not dig it down")


func _dist(p: RockCut.Profile, w: Vector2) -> float:
	var best: float = INF
	for q: Vector2 in p.line:
		best = minf(best, q.distance_to(w))
	return best


func test_no_carved_face_is_hidden_by_the_cut_ground() -> void:
	var g: TerrainGrid = _scarp()
	var got: Array = _cut(g)
	var fms: Array[RockFormations.Formation] = got[0] as Array[RockFormations.Formation]
	if fms.is_empty():
		expect(false, "a face to carve")
		return
	var fm: RockFormations.Formation = fms[0]
	var field: RockCut.Field = RockCut.Field.make(fms)
	var style: RockCarveStyle = RockFormationRules.new().carve_style()
	var plan: RockCarvePlan = RockCarvePlan.build(fm, g, style)
	var cs: RockCarve.Cells = RockCarve.cells(plan)
	var checked: int = 0
	var hidden: int = 0
	var worst: float = 0.0
	for blk: RockCarve.Block in RockCarve.blocks(cs):
		for f: RockCarve.RockFace in blk.faces:
			for k: int in f.frame.size():
				var q: Vector3 = f.frame[k]
				var u: float = q.x
				# The face between the silt at its foot and just under the top, in front of the top's front: the part that
				# shows. (Below, it stands in the silt; behind the top's front, the silt banks over it.)
				var vt: float = plan.wall(u) - plan.tanb * (plan.ip(u, plan.top_slab) - plan.foot)
				if q.y < plan.ip(u, plan.ft_u) + RockCut.APRON_M + 0.5 or q.y > plan.ip(u, plan.top_slab) - 1.0 or q.z < vt + 1.0:
					continue
				if plan.w_end(u) < 0.95:
					continue
				var w: Vector3 = f.world[k]
				var ground: float = field.height_at(w.x, w.z, g.sample(w.x, w.z))
				checked += 1
				if ground > w.y + 0.3:
					hidden += 1
					worst = maxf(worst, ground - w.y)
	expect(checked > 500, "points to check: %d" % checked)
	expect_eq(hidden, 0, "no face point stands under the cut ground (worst %.2f m)" % worst)


func test_the_macro_cut_is_the_field_at_cell_centres_and_off_leaves_the_ground() -> void:
	var g: TerrainGrid = _scarp()
	var got: Array = _cut(g)
	var fms: Array[RockFormations.Formation] = got[0] as Array[RockFormations.Formation]
	var cut: TerrainGrid = (got[1] as RockCut.Result).height
	var field: RockCut.Field = RockCut.Field.make(fms)
	var off: int = 0
	for j: int in g.nz:
		for i: int in g.nx:
			var w: Vector2 = g.cell_to_world(i, j)
			var k: int = g.index(i, j)
			if absf(field.height_at(w.x, w.y, g.data[k]) - cut.data[k]) > 1.0e-3:
				off += 1
	expect(off <= g.data.size() / 200, "the macro cut matches the field: %d cells differ" % off)
	var rules: RockFormationRules = RockFormationRules.new()
	rules.cut = false
	var none: RockCut.Result = RockCut.run(fms, g, rules)
	expect(none.height.data == g.data, "cut off: the ground stays")


func test_detail_samples_take_the_cut_the_same_in_any_window() -> void:
	var g: TerrainGrid = _scarp()
	var got: Array = _cut(g)
	var c: TerrainDetailTile.Context = TerrainDetailTile.Context.new()
	c.cut = RockCut.Field.make(got[0] as Array[RockFormations.Formation])
	var cell: float = 2.0
	var w: int = 40
	# Two windows overlapping by half: the shared samples agree, and every sample is the field's cut of its own ground.
	var windows: Array = []
	for x0: float in [-40.0, 0.0]:
		var h: PackedFloat32Array = PackedFloat32Array()
		h.resize(w * w)
		for j: int in w:
			for i: int in w:
				h[j * w + i] = g.sample(x0 + i * cell, -40.0 + j * cell)
		TerrainDetailTile._cut_back(c, h, x0, -40.0, cell, w)
		windows.append(h)
	var a: PackedFloat32Array = windows[0]
	var b: PackedFloat32Array = windows[1]
	var shift: int = 20
	var differ: int = 0
	var lowered: int = 0
	for j: int in w:
		for i: int in range(shift, w):
			if absf(a[j * w + i] - b[j * w + i - shift]) > 1.0e-4:
				differ += 1
			var x: float = -40.0 + i * cell
			var z: float = -40.0 + j * cell
			if a[j * w + i] < g.sample(x, z) - 0.5:
				lowered += 1
	expect_eq(differ, 0, "overlapping windows agree")
	expect(lowered > 50, "the detail samples are cut: %d" % lowered)


## The small map of the cache tests on a seed with a face, with and without the cut.
func _small_maps() -> Array:
	if not _maps.is_empty():
		return _maps
	var make: Callable = func(cut: bool) -> TerrainOutput:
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
		rules.formation.cut = cut
		return TerrainGenerator.generate(preset, stations, rules, 4, NetworkTuning.new(), true)
	_maps = [make.call(true), make.call(false)]
	return _maps


func test_the_generator_output_stands_on_the_cut_ground_and_cables_follow_it() -> void:
	var maps: Array = _small_maps()
	var cut: TerrainOutput = maps[0]
	var nat: TerrainOutput = maps[1]
	expect(cut.ok and nat.ok, "both runs viable")
	if not (cut.ok and nat.ok):
		return
	expect(not cut.formations.is_empty() and cut.formations[0].cut != null, "a face, with its cut profile")
	var lowered: int = 0
	var raised: int = 0
	for k: int in cut.height.data.size():
		lowered += 1 if cut.height.data[k] < nat.height.data[k] - 0.5 else 0
		raised += 1 if cut.height.data[k] > nat.height.data[k] + 1.0e-4 else 0
	expect(lowered > 0, "the output's ground is cut: %d cells" % lowered)
	expect_eq(raised, 0, "and nowhere raised")
	# The network was routed and draped over the cut ground: no cable runs under it, most of each lies on it.
	var on: int = 0
	var under: int = 0
	var total: int = 0
	for l: NetworkLine in cut.network.lines:
		# Not the two ends: those are plugs in glands, on a levelled pad the macro grid does not hold.
		for k: int in range(1, l.polyline.size() - 1):
			var q: Vector3 = l.polyline[k]
			var y: float = cut.height.sample(q.x, q.z)
			total += 1
			under += 1 if q.y < y - 0.05 else 0
			on += 1 if absf(q.y - y) < 0.01 else 0
	expect(total > 0, "cables")
	expect_eq(under, 0, "no cable point lies under the cut ground")
	expect(on > total / 2, "the routes lie on the cut ground: %d of %d points" % [on, total])
	# Decoration is placed on the output's ground: at a point the cut lowered, that is the cut height.
	var dec: Array[Decorator.Placed] = Decorator.place(cut, DecorationRegistry.load_dir(), cut.formations[0].bounds(80.0))
	var in_cut: int = 0
	var off: int = 0
	for d: Decorator.Placed in dec:
		if d.keep_y:
			continue
		# The ground it was placed on: its origin less the lift, back up its own axis by the burial.
		var sc: float = d.transform.basis.y.length()
		var o: Vector3 = d.transform.origin + d.transform.basis.y.normalized() * d.def.burial_depth * sc
		var ground_y: float = o.y - d.lift
		var y: float = cut.height.sample(o.x, o.z)
		if nat.height.sample(o.x, o.z) - y > 1.0:
			in_cut += 1
			off += 1 if absf(ground_y - y) > 0.05 else 0
	expect(in_cut > 0, "decoration placed in the cut")
	expect_eq(off, 0, "decoration in the cut sits on the cut ground (%d checked)" % in_cut)
