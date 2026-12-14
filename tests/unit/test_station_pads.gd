extends TestCase
## Generated stations, the terrain interface (M32.4, #2319): a compound's site is loose (relief limited over a small
## core, the footprint not levelled), and the detail terrain takes small late pads made from the station program.

const LIBRARY: StructureLibrary = preload("res://assets/station_gen/library.tres")
const RESEARCH: StationRecipeRules = preload("res://assets/station_gen/rules/research.tres")
const SITING: SitingRules = preload("res://assets/station_gen/siting.tres")

const CELL: float = 10.0
const N: int = 41
const SEED: int = 4242


func _preset() -> MapPreset:
	var p: MapPreset = MapPreset.new()
	p.width_m = (N - 1) * CELL
	p.length_m = (N - 1) * CELL
	return p


## A rolling shelf with a scarp across it, as in test_terrain_detail.gd.
func _output() -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(N, N, CELL)
	out.sediment = TerrainGrid.create(N, N, CELL)
	for j: int in range(N):
		for i: int in range(N):
			var x: float = out.height.x_of(i)
			var z: float = out.height.z_of(j)
			var y: float = -200.0 - 0.05 * x + 60.0 * smoothstep(-40.0, 40.0, z) + 6.0 * sin(x * 0.03) * cos(z * 0.04)
			out.height.set_cell(i, j, y)
			out.sediment.set_cell(i, j, 3.0)
	return out


func _list(entries: Array[StationEntry]) -> StationList:
	var l: StationList = StationList.new()
	l.stations = entries
	return l


func _loose(out: TerrainOutput, id: StringName, x: float, z: float) -> StationEntry:
	var s: StationEntry = StationEntry.new()
	s.id = id
	s.footprint_m = 45.0
	s.max_relief_m = 12.0
	s.core_m = 15.0
	s.levels_footprint = false
	var p: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
	p.id = id
	p.x = x
	p.z = z
	p.footprint_m = s.footprint_m
	out.placements[id] = p
	return s


func _tile(out: TerrainOutput, stations: StationList, tx: int, tz: int,
		stamps: Array[TerrainStamp] = []) -> TerrainDetailTile.Tile:
	var ctx: TerrainDetailTile.Context = TerrainDetailTile.prepare(out, stations, _preset(), TerrainRules.new(), null, {},
			stamps)
	return TerrainDetailTile.build(out, stations, _preset(), TerrainRules.new(), tx, tz, SEED, ctx)


func _world(t: TerrainDetailTile.Tile, i: int, j: int) -> Vector2:
	return t.origin + Vector2(i, j) * t.cell_m


func test_a_loose_site_is_not_levelled() -> void:
	var out: TerrainOutput = _output()
	var bare: TerrainDetailTile.Tile = _tile(out, _list([]), 1, 1)
	var s: StationEntry = _loose(out, &"lab", -64.0, -40.0)
	var t: TerrainDetailTile.Tile = _tile(out, _list([s]), 1, 1)
	expect(t.pad(&"lab") == null, "no footprint pad for a loose site")
	expect_eq(t.height, bare.height, "the ground is as if no station were there")


func test_a_late_pad_levels_its_rectangle_across_a_tile_seam() -> void:
	var out: TerrainOutput = _output()
	var seam: float = TerrainDetailTile.tile_origin(_preset(), 2, 1).x
	var rect: Rect2 = Rect2(seam - 12.0, -60.0, 24.0, 16.0)
	var level: float = -203.0
	var stamps: Array[TerrainStamp] = [TerrainStamp.make(rect, level, true, 6.0)]
	var bare: TerrainDetailTile.Tile = _tile(out, _list([]), 1, 1)
	var l: TerrainDetailTile.Tile = _tile(out, _list([]), 1, 1, stamps)
	var r: TerrainDetailTile.Tile = _tile(out, _list([]), 2, 1, stamps)
	var inside: int = 0
	var worst: float = 0.0
	for t: TerrainDetailTile.Tile in [l, r]:
		for j: int in range(t.n):
			for i: int in range(t.n):
				if rect.has_point(_world(t, i, j)):
					inside += 1
					worst = maxf(worst, absf(t.get_height(i, j) - level))
	expect(inside > 40, "the pad covers vertices in both tiles (%d)" % inside)
	expect(worst < 1.0e-4, "level inside the rectangle (worst %.5f m)" % worst)
	var seam_diff: float = 0.0
	for k: int in range(l.n):
		seam_diff = maxf(seam_diff, absf(l.get_height(l.n - 1, k) - r.get_height(0, k)))
	expect(seam_diff <= 0.01, "tiles agree on the seam (%.4f m)" % seam_diff)
	var far: int = 0
	var moved: float = 0.0
	for j: int in range(l.n):
		for i: int in range(l.n):
			if not stamps[0].reach().has_point(_world(l, i, j)):
				far += 1
				moved = maxf(moved, absf(l.get_height(i, j) - bare.get_height(i, j)))
	expect(far > 0 and moved == 0.0, "the ground past the blend is untouched (%.4f m)" % moved)


func test_a_cut_stamp_only_cuts() -> void:
	var out: TerrainOutput = _output()
	var rect: Rect2 = Rect2(-100.0, -60.0, 40.0, 40.0)
	var bare: TerrainDetailTile.Tile = _tile(out, _list([]), 1, 1)
	# A level halfway through the ground there: some is above it, some below.
	var hs: Array[float] = []
	for j: int in range(bare.n):
		for i: int in range(bare.n):
			if rect.has_point(_world(bare, i, j)):
				hs.append(bare.get_height(i, j))
	hs.sort()
	var level: float = hs[hs.size() / 2]
	var t: TerrainDetailTile.Tile = _tile(out, _list([]), 1, 1, [TerrainStamp.make(rect, level, false, 6.0)])
	var raised: int = 0
	var above: int = 0
	for j: int in range(t.n):
		for i: int in range(t.n):
			var h: float = t.get_height(i, j)
			if h > bare.get_height(i, j) + 1.0e-5:
				raised += 1
			if rect.has_point(_world(t, i, j)) and h > level + 1.0e-4:
				above += 1
	expect_eq(raised, 0, "a cut never raises the ground")
	expect_eq(above, 0, "nothing inside the rectangle stands above the level")


func test_no_boulders_on_a_late_pad() -> void:
	var out: TerrainOutput = _output()
	var origin: Vector2 = TerrainDetailTile.tile_origin(_preset(), 1, 1)
	var rect: Rect2 = Rect2(origin, Vector2(128.0, 128.0))
	var t: TerrainDetailTile.Tile = _tile(out, _list([]), 1, 1, [TerrainStamp.make(rect, -200.0, true, 4.0)])
	expect_eq(t.boulders.size(), 0, "a pad over the whole tile keeps every boulder off")


func test_the_core_limits_relief_only_at_the_centre() -> void:
	# A bowl: flat within 31 m of the centre (past every node the core's relief test reads), rising steeply past it.
	var h: TerrainGrid = TerrainGrid.create(N, N, CELL)
	for j: int in range(N):
		for i: int in range(N):
			var d: float = Vector2(h.x_of(i), h.z_of(j)).length()
			h.set_cell(i, j, -200.0 + maxf(0.0, d - 31.0) * 1.5)
	var s: StationEntry = StationEntry.new()
	s.id = &"lab"
	s.depth_band = Vector2(-300.0, 0.0)
	s.footprint_m = 45.0
	s.max_relief_m = 12.0
	var centre: int = (N / 2) * N + N / 2
	var whole: PackedByteArray = TerrainEarlyGate.candidate_mask(h, _preset(), s, 0.0)
	expect_eq(whole[centre], 0, "the whole 45 m footprint is too steep")
	s.core_m = 15.0
	var core: PackedByteArray = TerrainEarlyGate.candidate_mask(h, _preset(), s, 0.0)
	expect_eq(core[centre], 1, "the 15 m core is flat enough")
	expect(s.relief_text().contains("core"), "the gate says it tested a core: %s" % s.relief_text())


func test_the_research_site_is_loose_and_its_core_holds_the_fallback() -> void:
	var brief: StationBrief = StationBrief.new()
	brief.id = &"lab"
	brief.station_class = &"research"
	brief.crew = 10
	var recipe: CompoundRecipe = CompoundRecipe.build(brief, RESEARCH, LIBRARY)
	var e: StationEntry = recipe.site_entry()
	expect(not e.levels_footprint, "the terrain levels none of a compound's site")
	expect_eq(e.core_m, RESEARCH.site_core_m)
	expect(e.is_valid(), "the entry is valid")
	expect_eq(RESEARCH.core_problems(LIBRARY, SITING), PackedStringArray(), "the fallback fits the core")
	var tight: StationRecipeRules = RESEARCH.duplicate() as StationRecipeRules
	tight.site_core_m = 10.0
	tight.site_max_relief_m = 20.0
	expect_eq(tight.core_problems(LIBRARY, SITING).size(), 2, "a core too small and too rough is reported twice")


## Any site whose core passes the gate holds the fallback: on a bowl too steep for anything else, the ladder ends on
## the fallback and the ground under it is within its stilts.
func test_the_fallback_stands_on_any_core_the_gate_passes() -> void:
	var out: TerrainOutput = TerrainOutput.new()
	out.ok = true
	out.height = TerrainGrid.create(N, N, CELL)
	for j: int in range(N):
		for i: int in range(N):
			var p: Vector2 = Vector2(out.height.x_of(i), out.height.z_of(j))
			# Steep past the core, and the core tilted so its relief sits just inside the 12 m limit.
			var y: float = -200.0 + maxf(0.0, p.length() - 31.0) * 3.0 + p.x * 0.19
			out.height.set_cell(i, j, y)
	var brief: StationBrief = StationBrief.new()
	brief.id = &"lab"
	brief.station_class = &"research"
	brief.crew = 10
	var recipe: CompoundRecipe = CompoundRecipe.build(brief, RESEARCH, LIBRARY)
	var e: StationEntry = recipe.site_entry()
	e.depth_band = Vector2(-400.0, 400.0)
	var mask: PackedByteArray = TerrainEarlyGate.candidate_mask(out.height, _preset(), e, 0.0)
	expect_eq(mask[(N / 2) * N + N / 2], 1, "the gate passes the centre")
	var res: StationSiter.Result = StationSiter.run(recipe, LIBRARY, SITING, out, Vector2.ZERO, 3)
	expect(res.program != null and not res.program.structures.is_empty(), "something is sited")
	if res.program == null:
		return
	for p: StationProgram.Placed in res.program.structures:
		var def: StructureDef = LIBRARY.structure(p.structure)
		var rect: Rect2 = StationSiter.support_rect(def, Vector2(p.cell) * StationProgram.GRID_M, p.turns)
		var lo: float = INF
		var hi: float = -INF
		for a: int in range(9):
			for b: int in range(9):
				var y: float = out.height.sample(rect.position.x + rect.size.x * a / 8.0, rect.position.y + rect.size.y * b / 8.0)
				lo = minf(lo, y)
				hi = maxf(hi, y)
		expect(hi - lo <= maxf(def.stilt_max_m, SITING.slab_max_gap_m) + 1.0e-3,
				"%s (rung %d) stands: %.1f m of ground under it, stilts to %.1f m" % [p.slot, res.rung, hi - lo, def.stilt_max_m])


func test_pads_follow_the_program() -> void:
	var program: StationProgram = StationProgram.new()
	var cantilever: StructureDef = null
	var grounded: StructureDef = null
	for d: StructureDef in LIBRARY.structures:
		if d.support == &"cantilever" and cantilever == null:
			cantilever = d
		elif d.support == &"ground" and grounded == null:
			grounded = d
	expect(cantilever != null and grounded != null, "the library has both supports")
	if cantilever == null or grounded == null:
		return
	var slab: StationProgram.Placed = StationProgram.Placed.new()
	slab.slot = &"a_1"
	slab.structure = grounded.id
	slab.cell = Vector2i(20, -40)
	slab.base_cm = -19850
	slab.turns = 1
	slab.pad = true
	var stilts: StationProgram.Placed = StationProgram.Placed.new()
	stilts.slot = &"b_1"
	stilts.structure = grounded.id
	stilts.cell = Vector2i(-120, 60)
	stilts.base_cm = -19500
	stilts.pad = false
	var hung: StationProgram.Placed = StationProgram.Placed.new()
	hung.slot = &"c_1"
	hung.structure = cantilever.id
	hung.cell = Vector2i(140, 100)
	hung.base_cm = -20000
	hung.turns = 2
	hung.pad = true
	program.structures = [slab, stilts, hung]

	var st: Array[TerrainStamp] = StationPads.stamps(program, LIBRARY, SITING)
	expect_eq(st.size(), 4, "a pad, a cut under the stilts, and the cantilever's pad and overhang cut")
	if st.size() != 4:
		return
	var c: Vector2 = Vector2(slab.cell) * StationProgram.GRID_M
	expect(st[0].fill, "a slab gets a filled pad")
	expect(is_equal_approx(st[0].level, -198.5 - SITING.slab_m), "at the slab's underside: %.2f" % st[0].level)
	expect_eq(st[0].rect, StationSiter.footprint_rect(grounded, c, 1).grow(SITING.pad_margin_m), "its footprint and margin")
	expect(not st[1].fill, "stilts only cut")
	expect(is_equal_approx(st[1].level, -195.0 - SITING.stilt_clearance_m), "to the stilts' clearance: %.2f" % st[1].level)
	var hc: Vector2 = Vector2(hung.cell) * StationProgram.GRID_M
	expect_eq(st[2].rect, StationSiter.support_rect(cantilever, hc, 2).grow(SITING.pad_margin_m),
			"a cantilever's pad is under its supported part")
	expect(not st[3].fill and st[3].rect == StationSiter.overhang_rect(cantilever, hc, 2), "its overhang is only cut")
	expect_eq(StationPads.stamps(StationProgram.from_bytes(program.to_bytes()), LIBRARY, SITING).size(), 4,
			"the same stamps from the program a peer receives")
