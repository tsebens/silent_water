extends TestCase
## Generated stations, step 2 (M32.2): siting the research station's structures on small synthetic terrain slices.
## A shelf with a chasm along one side takes every structure at the first rung, the dock by the chasm; so does a
## plain shelf with no chasm, the dock on the flat. A slope too steep for any stilts falls to the fallback structure.

const LIBRARY: StructureLibrary = preload("res://assets/station_gen/library.tres")
const RESEARCH: StationRecipeRules = preload("res://assets/station_gen/rules/research.tres")
const SITING: SitingRules = preload("res://assets/station_gen/siting.tres")

const CELLS: int = 30
const CELL_M: float = 10.0
const SHELF_Y: float = -200.0
const CHASM_Y: float = -260.0
## The chasm's edge: the shelf runs to z = 40, the floor drops beyond it.
const EDGE_Z: float = 40.0


func _recipe() -> CompoundRecipe:
	var b: StationBrief = StationBrief.new()
	b.id = &"research_a"
	b.station_class = &"research"
	b.crew = 10
	return CompoundRecipe.build(b, RESEARCH, LIBRARY)


## A shelf tilted by [param tilt] (rise per metre along x), dropping into a chasm beyond [constant EDGE_Z]; the chasm
## field is metres to its edge.
func _shelf(with_chasm: bool = true, tilt: float = 0.02) -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(CELLS, CELLS, CELL_M)
	var chasm: TerrainGrid = TerrainGrid.create(CELLS, CELLS, CELL_M, INF)
	for j: int in range(CELLS):
		for i: int in range(CELLS):
			var p: Vector2 = out.height.cell_to_world(i, j)
			var y: float = SHELF_Y + p.x * tilt - p.y * 0.01
			if with_chasm and p.y > EDGE_Z:
				y = CHASM_Y
			out.height.set_cell(i, j, y)
			if with_chasm:
				chasm.set_cell(i, j, maxf(0.0, EDGE_Z - p.y))
	out.features[&"chasm"] = chasm
	out.ok = true
	return out


func _site(terrain: TerrainOutput, seed_value: int = 7) -> StationSiter.Result:
	return StationSiter.run(_recipe(), LIBRARY, SITING, terrain, Vector2(0.0, 0.0), seed_value)


func _centre(p: StationProgram.Placed) -> Vector2:
	return Vector2(p.cell) * StationProgram.GRID_M


func _footprint(p: StationProgram.Placed) -> Rect2:
	var size: Vector2 = LIBRARY.structure(p.structure).size_m()
	if p.turns % 2 == 1:
		size = Vector2(size.y, size.x)
	return Rect2(_centre(p) - size / 2.0, size)


func _of_kind(program: StationProgram, kind: StringName) -> StationProgram.Placed:
	for p: StationProgram.Placed in program.structures:
		if LIBRARY.structure(p.structure).kind == kind:
			return p
	return null


func test_shipped_siting_rules_and_fallback() -> void:
	expect(SITING != null, "siting rules load")
	var fallback: StructureDef = LIBRARY.structure(SITING.fallback_structure)
	expect(fallback != null, "the fallback structure is in the library")
	if fallback != null:
		expect_eq(fallback.kind, &"compact", "the fallback is a compact station")


func test_shelf_takes_every_structure_at_the_first_rung() -> void:
	var r: StationSiter.Result = _site(_shelf())
	expect_eq(r.rung, StationSiter.RUNG_FIRST, "rung; rejections %s" % r.rejections)
	expect_eq(r.program.structures.size(), 5, "five structures")
	expect_eq(r.program.problems(LIBRARY), PackedStringArray(), "program problems")
	_expect_required_tunnels(r)
	for p: StationProgram.Placed in r.program.structures:
		expect(LIBRARY.structure(p.structure) != null, "%s is a library shell" % p.structure)
		expect(_centre(p).length() <= _recipe().footprint_m, "%s inside the site" % p.slot)


func test_same_seed_gives_the_same_program() -> void:
	var a: StationSiter.Result = _site(_shelf(), 21)
	var b: StationSiter.Result = _site(_shelf(), 21)
	expect_eq(a.program.to_bytes(), b.program.to_bytes(), "byte-identical programs")


func test_structures_do_not_overlap() -> void:
	var program: StationProgram = _site(_shelf()).program
	var rects: Array[Rect2] = []
	for p: StationProgram.Placed in program.structures:
		rects.append(_footprint(p))
	for i: int in range(rects.size()):
		for k: int in range(i + 1, rects.size()):
			expect(not rects[i].grow(-0.01).intersects(rects[k].grow(-0.01)),
				"%s and %s overlap" % [program.structures[i].slot, program.structures[k].slot])


func test_dock_sits_by_the_chasm_and_reactor_apart_from_habitat() -> void:
	var terrain: TerrainOutput = _shelf()
	var program: StationProgram = _site(terrain).program
	var dock: StationProgram.Placed = _of_kind(program, &"dock")
	var reactor: StationProgram.Placed = _of_kind(program, &"reactor")
	var habitat: StationProgram.Placed = _of_kind(program, &"habitat")
	expect(dock != null and reactor != null and habitat != null, "dock, reactor and habitat placed")
	if dock == null or reactor == null or habitat == null:
		return
	var chasm: TerrainGrid = terrain.features[&"chasm"] as TerrainGrid
	var dock_req: StructureRequirement = RESEARCH.requirement(&"dock")
	expect(chasm.sample(_centre(dock).x, _centre(dock).y) <= dock_req.needs_within_m, "dock within reach of the chasm")
	var reactor_req: StructureRequirement = RESEARCH.requirement(&"reactor")
	expect(_centre(reactor).distance_to(_centre(habitat)) >= reactor_req.apart_min_m - StationProgram.GRID_M,
		"reactor apart from the habitat")


func test_no_chasm_still_sites_the_dock_on_the_flat() -> void:
	var r: StationSiter.Result = _site(_shelf(false))
	expect_eq(r.rung, StationSiter.RUNG_FIRST, "rung; rejections %s" % r.rejections)
	expect_eq(r.program.structures.size(), 5, "five structures")
	expect(_of_kind(r.program, &"dock") != null, "a dock")
	expect_eq(r.program.problems(LIBRARY), PackedStringArray(), "program problems")
	_expect_required_tunnels(r)


func test_small_gap_stands_on_a_slab_and_large_on_stilts() -> void:
	var gentle: StationProgram = _site(_shelf(false, 0.0)).program
	for p: StationProgram.Placed in gentle.structures:
		expect(p.pad, "%s on a pad and slab on a near-level shelf" % p.slot)
	var steep: StationProgram = _site(_shelf(false, 0.25)).program
	var stilts: int = 0
	for p: StationProgram.Placed in steep.structures:
		if not p.pad:
			stilts += 1
	expect(stilts > 0, "some structure on stilts on a steep shelf")


func test_too_steep_falls_back_to_the_compact_station() -> void:
	var r: StationSiter.Result = _site(_shelf(false, 1.0))
	expect_eq(r.rung, StationSiter.RUNG_FALLBACK, "rung")
	expect_eq(r.program.structures.size(), 1, "one structure")
	if r.program.structures.size() == 1:
		expect_eq(r.program.structures[0].structure, SITING.fallback_structure, "the fallback structure")
		expect(not r.program.structures[0].pad, "on stilts")
	expect(r.rejections.has("too much relief for stilts"), "refused for the relief: %s" % r.rejections)
	expect_eq(r.program.problems(LIBRARY), PackedStringArray(), "program problems")


## Every required link of the recipe has its tunnel, and every tunnel stays within its link's length and the kit's
## detour.
func _expect_required_tunnels(r: StationSiter.Result) -> void:
	var recipe: CompoundRecipe = _recipe()
	for l: CompoundRecipe.Link in recipe.links:
		var found: StationProgram.Tunnel = null
		for t: StationProgram.Tunnel in r.program.tunnels:
			if (t.a_slot == l.a and t.b_slot == l.b) or (t.a_slot == l.b and t.b_slot == l.a):
				found = t
		if found == null:
			expect(not l.required, "required tunnel %s-%s routed" % [l.a, l.b])
			continue
		expect(found.length_m() <= l.max_length_m * SITING.kit().detour_max + 0.01, "%s-%s within its length" % [l.a, l.b])
	expect_eq(r.program.tunnels.size() + r.dropped.size(),
		recipe.links.size(), "a tunnel or a note for every link: dropped %s" % r.dropped)
