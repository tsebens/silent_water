extends TestCase
## Generated stations, step 2 (M32.2): siting the research station's structures on small synthetic terrain slices.
## A shelf with a chasm along one side should take every structure at the first rung; a slice with no chasm cannot
## take the dock, and so falls down the ladder to the single fallback structure.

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


## A gently tilted shelf, dropping into a chasm beyond [constant EDGE_Z]; the chasm field is metres to its edge.
func _shelf(with_chasm: bool = true) -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(CELLS, CELLS, CELL_M)
	var chasm: TerrainGrid = TerrainGrid.create(CELLS, CELLS, CELL_M, INF)
	for j: int in range(CELLS):
		for i: int in range(CELLS):
			var p: Vector2 = out.height.cell_to_world(i, j)
			var y: float = SHELF_Y + p.x * 0.02 - p.y * 0.01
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


func test_no_chasm_falls_back_to_the_compact_station() -> void:
	var r: StationSiter.Result = _site(_shelf(false))
	expect_eq(r.rung, StationSiter.RUNG_FALLBACK, "rung")
	expect_eq(r.program.structures.size(), 1, "one structure")
	if r.program.structures.size() == 1:
		expect_eq(r.program.structures[0].structure, SITING.fallback_structure, "the fallback structure")
	expect(r.rejections.has("too far from chasm") or r.rejections.has("dock approach not over a drop"),
		"the dock was refused for want of a chasm: %s" % r.rejections)
	expect_eq(r.program.problems(LIBRARY), PackedStringArray(), "program problems")
