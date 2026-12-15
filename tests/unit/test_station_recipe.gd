extends TestCase
## Generated stations, step 1 (M32.1): the definitions' checks, the research station recipe and its site entry, and
## the station program's round trip.

const LIBRARY: StructureLibrary = preload("res://assets/station_gen/library.tres")
const RESEARCH: StationRecipeRules = preload("res://assets/station_gen/rules/research.tres")


func _brief(crew: int = 10, station_class: StringName = &"research") -> StationBrief:
	var b: StationBrief = StationBrief.new()
	b.id = &"research_a"
	b.station_class = station_class
	b.crew = crew
	return b


func _link_keys(recipe: CompoundRecipe) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for l: CompoundRecipe.Link in recipe.links:
		out.append("%s-%s:%s" % [l.a, l.b, l.required])
	return out


func test_shipped_library_and_rules_are_sound() -> void:
	expect_eq(LIBRARY.problems(), PackedStringArray(), "library")
	expect_eq(RESEARCH.problems(), PackedStringArray(), "research rules")
	for kind: StringName in [&"habitat", &"lab", &"maintenance", &"dock", &"reactor"]:
		expect(LIBRARY.of_kind(kind).size() >= 2, "at least two %s shells to choose from" % kind)


func test_research_recipe_has_each_structure_and_its_links() -> void:
	var recipe: CompoundRecipe = CompoundRecipe.build(_brief(), RESEARCH, LIBRARY)
	expect(recipe.is_valid(), "valid: %s" % recipe.problems)
	var ids: PackedStringArray = PackedStringArray()
	for s: CompoundRecipe.Slot in recipe.slots:
		ids.append(s.id)
	expect_eq(ids, PackedStringArray(["habitat_1", "lab_1", "maintenance_1", "dock_1", "reactor_1"]))
	expect_eq(_link_keys(recipe), PackedStringArray([
		"habitat_1-lab_1:true", "habitat_1-maintenance_1:true", "dock_1-maintenance_1:true", "reactor_1-maintenance_1:false"]))


func test_a_larger_crew_adds_chained_habitats() -> void:
	var rules: StationRecipeRules = RESEARCH.duplicate(true) as StationRecipeRules
	rules.crew_max = 40
	var recipe: CompoundRecipe = CompoundRecipe.build(_brief(30), rules, LIBRARY)
	expect(recipe.is_valid(), "valid: %s" % recipe.problems)
	expect_eq(recipe.slots_of(&"habitat").size(), 3, "30 crew at 12 per habitat")
	var keys: PackedStringArray = _link_keys(recipe)
	expect(keys.has("habitat_2-habitat_1:true") and keys.has("habitat_3-habitat_2:true"), "extra habitats chain: %s" % keys)
	expect(keys.has("habitat_3-lab_1:true"), "each habitat links to the lab")
	var small: CompoundRecipe = CompoundRecipe.build(_brief(10), rules, LIBRARY)
	expect(recipe.footprint_m > small.footprint_m, "more structures need a wider site")


func test_site_entry_is_a_valid_terrain_entry() -> void:
	var recipe: CompoundRecipe = CompoundRecipe.build(_brief(), RESEARCH, LIBRARY)
	var entry: StationEntry = recipe.site_entry()
	var list: StationList = StationList.new()
	list.stations = [entry]
	expect_eq(list.problems(), PackedStringArray())
	expect_eq(entry.id, &"research_a")
	# Area: the largest shell of each kind (560 + 280 + 400 + 120 + 216 m²) times a spread of 4 is a 44.8 m radius;
	# the reactor's 50 m from the habitat needs 25 m plus the habitat's 17.2 m half-diagonal. Rounded up: 45 m.
	expect_eq(entry.footprint_m, 45.0)
	expect_eq(entry.max_relief_m, RESEARCH.site_max_relief_m)
	expect_eq(entry.attractors.size(), 1, "the dock's chasm")
	expect_eq(entry.attractors[0].feature, &"chasm")
	expect(not entry.attractors[0].has_limit(), "the dock prefers a chasm, so the attractor only pulls")
	expect(entry.attractors[0].weight > 0.0, "and it does pull")


func test_recipe_is_the_same_every_time() -> void:
	var a: CompoundRecipe = CompoundRecipe.build(_brief(), RESEARCH, LIBRARY)
	var b: CompoundRecipe = CompoundRecipe.build(_brief(), RESEARCH, LIBRARY)
	expect_eq(_link_keys(a), _link_keys(b))
	expect_eq(a.footprint_m, b.footprint_m)


func test_recipe_reports_what_it_cannot_build() -> void:
	expect(not CompoundRecipe.build(_brief(20), RESEARCH, LIBRARY).is_valid(), "crew above the class's range")
	expect(not CompoundRecipe.build(_brief(10, &"hub"), RESEARCH, LIBRARY).is_valid(), "brief and rules of different classes")
	var no_dock: StructureLibrary = LIBRARY.duplicate() as StructureLibrary
	no_dock.structures = []
	for s: StructureDef in LIBRARY.structures:
		if s.kind != &"dock":
			no_dock.structures.append(s)
	var recipe: CompoundRecipe = CompoundRecipe.build(_brief(), RESEARCH, no_dock)
	expect(recipe.problems.has("the library has no dock"), "names the missing kind: %s" % recipe.problems)


func test_structure_checks() -> void:
	var d: StructureDef = (LIBRARY.structure(&"dock_arm") as StructureDef).duplicate(true) as StructureDef
	expect_eq(d.problems(), PackedStringArray())
	d.sockets[0].cell = Vector2i(5, 5)
	expect(d.problems().size() == 1, "a socket off its edge: %s" % d.problems())
	d = (LIBRARY.structure(&"dock_arm") as StructureDef).duplicate(true) as StructureDef
	d.overhang_cells = 0
	expect(not d.problems().is_empty(), "a cantilever without an overhang")
	d = (LIBRARY.structure(&"dock_arm") as StructureDef).duplicate(true) as StructureDef
	d.sockets = [d.sockets[0]]
	expect(not d.problems().is_empty(), "a dock without a collar")


func test_layout_checks() -> void:
	var l: LayoutTemplate = (LIBRARY.layout(&"lab_science") as LayoutTemplate).duplicate(true) as LayoutTemplate
	expect_eq(l.problems(), PackedStringArray())
	l.doors = l.doors.slice(0, 4)
	expect(l.problems().size() == 1, "the sample store is cut off: %s" % l.problems())
	var d: DoorSpec = DoorSpec.new()
	d.a = &"hall"
	d.b = &"nowhere"
	l.doors.append(d)
	expect(l.problems().size() == 2, "a door to a room the template lacks")


func _program() -> StationProgram:
	var p: StationProgram = StationProgram.new()
	p.station_id = &"research_a"
	p.seed_value = 7
	p.rung = 1
	for e: Array in [[&"maintenance_1", &"maintenance_hall", &"maintenance_workshop"], [&"dock_1", &"dock_arm", &"dock_closed"]]:
		var s: StationProgram.Placed = StationProgram.Placed.new()
		s.slot = e[0]
		s.structure = e[1]
		s.layout = e[2]
		s.cell = Vector2i(120, -40)
		s.base_cm = -31250
		s.turns = 2
		s.pad = true
		p.structures.append(s)
	var t: StationProgram.Tunnel = StationProgram.Tunnel.new()
	t.a_slot = &"dock_1"
	t.a_socket = &"t_back"
	t.b_slot = &"maintenance_1"
	t.b_socket = &"t_front"
	# Out of the dock's socket, round a dog-leg at a 1 m radius, into the hall's.
	var a: Vector2 = _socket_point(p.structures[1], &"t_back")
	var b: Vector2 = _socket_point(p.structures[0], &"t_front")
	var vertices: PackedVector2Array = PackedVector2Array([a, a.lerp(b, 0.5) + Vector2(3.0, 0.0), b])
	var length: float = TunnelPath.make(vertices, 1.0, PackedVector2Array()).length()
	t.set_geometry(vertices, 1.0, PackedVector2Array([Vector2(0.0, -312.5), Vector2(length, -312.5)]))
	p.tunnels.append(t)
	return p


static func _socket_point(placed: StationProgram.Placed, socket: StringName) -> Vector2:
	var def: StructureDef = LIBRARY.structure(placed.structure)
	for so: StructureSocket in def.sockets_of(&"tunnel"):
		if so.id == socket:
			return StationSiter.socket_world(def, Vector2(placed.cell) * StationProgram.GRID_M, placed.turns, so)
	return Vector2.ZERO


func test_program_round_trips_through_bytes() -> void:
	var p: StationProgram = _program()
	expect_eq(p.problems(LIBRARY), PackedStringArray())
	var back: StationProgram = StationProgram.from_bytes(p.to_bytes())
	expect(back != null, "decodes")
	expect_eq(back.to_dict(), p.to_dict())
	expect(StationProgram.from_bytes(PackedByteArray([1, 2, 3])) == null, "garbage is not a program")
	var old: Dictionary = p.to_dict()
	old["version"] = StationProgram.VERSION + 1
	expect(StationProgram.from_dict(old) == null, "another version is refused")


func test_program_checks() -> void:
	var p: StationProgram = _program()
	p.structures[0].layout = &"lab_science"
	p.structures[1].turns = 4
	p.tunnels[0].b_socket = &"t_nowhere"
	expect_eq(p.problems(LIBRARY).size(), 3, "layout outside the fit table, bad rotation, missing socket: %s" % p.problems(LIBRARY))


func test_program_checks_tunnel_paths() -> void:
	var p: StationProgram = _program()
	var t: StationProgram.Tunnel = p.tunnels[0]
	t.profile_cm.resize(3)
	expect_eq(p.problems(LIBRARY).size(), 1, "a profile half a knot short: %s" % p.problems(LIBRARY))
	p = _program()
	t = p.tunnels[0]
	t.path_cm[0] += 10
	expect(" ".join(p.problems(LIBRARY)).contains("start and end on its sockets"), "off its socket: %s" % p.problems(LIBRARY))
	p = _program()
	t = p.tunnels[0]
	t.radius_cm = 100000
	expect(" ".join(p.problems(LIBRARY)).contains(t.path().problem) and t.path().problem != "",
		"a corner too tight for its radius: %s" % p.problems(LIBRARY))
	p = _program()
	t = p.tunnels[0]
	t.profile_cm[t.profile_cm.size() - 2] -= 200
	expect(" ".join(p.problems(LIBRARY)).contains("does not span the path"), "a profile short of the end: %s" % p.problems(LIBRARY))
	p = _program()
	t = p.tunnels[0]
	t.profile_cm = PackedInt32Array([0, 0, 500, 0, 300, 0, t.profile_cm[t.profile_cm.size() - 2], 0])
	expect(" ".join(p.problems(LIBRARY)).contains("runs backward"), "a profile doubling back: %s" % p.problems(LIBRARY))
	p = _program()
	var again: StationProgram.Tunnel = StationProgram.Tunnel.from_dict(p.tunnels[0].to_dict())
	p.tunnels.append(again)
	expect(" ".join(p.problems(LIBRARY)).contains("already joined"), "a socket joined twice: %s" % p.problems(LIBRARY))
