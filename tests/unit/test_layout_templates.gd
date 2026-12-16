extends TestCase
## Layout templates, play gates and the fit table (M32.6, #2321): the slicing trees, the gates on the room graph, the
## arrangement of rooms in a shell and the library's fit table.

const LIBRARY: StructureLibrary = preload("res://assets/station_gen/library.tres")


func _room(id: String, lo: Vector2i, hi: Vector2i, extra: Dictionary = {}) -> RoomSpec:
	var r: RoomSpec = RoomSpec.new()
	r.id = StringName(id)
	r.role = &"hall"
	r.min_cells = lo
	r.max_cells = hi
	r.level = extra.get("level", 0)
	r.passage = extra.get("passage", false)
	r.zone = extra.get("zone", &"")
	r.bunks = extra.get("bunks", 0)
	var needs: Array[StringName] = []
	needs.assign(extra.get("needs", []))
	r.needs = needs
	var anchors: Array[StringName] = []
	anchors.assign(extra.get("anchors", []))
	r.anchors = anchors
	return r


func _door(a: String, b: String, kind: StringName = &"manual", width: float = 1.2) -> DoorSpec:
	var d: DoorSpec = DoorSpec.new()
	d.a = StringName(a)
	d.b = StringName(b)
	d.kind = kind
	d.width_m = width
	return d


## A small sound template: a hall across the front of a 20 x 16 interior, three rooms behind it in a loop.
func _small() -> LayoutTemplate:
	var t: LayoutTemplate = LayoutTemplate.new()
	t.id = &"small"
	t.kind = &"lab"
	t.levels = PackedStringArray(["z(hall x(a b c))"])
	var rooms: Array[RoomSpec] = [
		_room("hall", Vector2i(12, 6), Vector2i(40, 8), {"passage": true}),
		_room("a", Vector2i(4, 6), Vector2i(10, 12)),
		_room("b", Vector2i(4, 6), Vector2i(10, 12), {"anchors": [&"survivors"]}),
		_room("c", Vector2i(4, 6), Vector2i(10, 12), {"needs": [&"window"]}),
	]
	t.rooms = rooms
	var doors: Array[DoorSpec] = [_door("hall", "a"), _door("hall", "b"), _door("a", "b", &"open"), _door("hall", "c")]
	t.doors = doors
	var ports: Array[StringName] = [&"hall"]
	t.port_rooms = ports
	return t


## A 24 x 20 footprint (20 x 16 inside a 2-cell wall) with a tunnel port mid-front.
func _shell(front_port_x: int = 12) -> StructureDef:
	var s: StructureDef = StructureDef.new()
	s.id = &"box"
	s.kind = &"lab"
	s.size_cells = Vector2i(24, 20)
	var p: StructureSocket = StructureSocket.new()
	p.id = &"t_front"
	p.cell = Vector2i(front_port_x, 0)
	p.facing = StructureSocket.FRONT
	var sockets: Array[StructureSocket] = [p]
	s.sockets = sockets
	return s


func _has(problems: PackedStringArray, fragment: String) -> bool:
	for p: String in problems:
		if p.contains(fragment):
			return true
	return false


# --- the slicing tree ------------------------------------------------------------------------------------------

func test_a_tree_parses_and_prints_back() -> void:
	var source: String = "z(x(commons galley) hall x(a b z(c d)))"
	var tree: LayoutSlice = LayoutSlice.parse(source)
	expect(tree != null)
	expect_eq(tree.text(), source)
	expect_eq(tree.rooms(), [&"commons", &"galley", &"hall", &"a", &"b", &"c", &"d"] as Array[StringName])


func test_malformed_trees_are_refused() -> void:
	for bad: String in ["x(a b", "x(a)", "y(a b)", "x(a b))", "", "(a b)"]:
		var errors: PackedStringArray = PackedStringArray()
		expect(LayoutSlice.parse(bad, errors) == null, "parsed '%s'" % bad)
		expect(not errors.is_empty(), "no reason for '%s'" % bad)


func test_a_split_sums_along_its_axis_and_shares_across_it() -> void:
	var t: LayoutTemplate = _small()
	var specs: Dictionary = {}
	for r: RoomSpec in t.rooms:
		specs[r.id] = r
	var tree: LayoutSlice = LayoutSlice.parse("x(a b c)")
	expect_eq(tree.box(specs), Vector4i(12, 30, 6, 12))
	expect_eq(t.trees()[0].box(specs), Vector4i(12, 30, 12, 20))


# --- the gates on the graph ------------------------------------------------------------------------------------

func test_the_small_template_passes_its_gates() -> void:
	expect_eq(_small().problems(), PackedStringArray())


func test_every_library_template_passes_its_gates() -> void:
	expect(LIBRARY.layouts.size() >= 6)
	for t: LayoutTemplate in LIBRARY.layouts:
		expect_eq(t.problems(), PackedStringArray(), str(t.id))


func test_trees_must_name_every_room_once_on_its_level() -> void:
	var t: LayoutTemplate = _small()
	t.levels = PackedStringArray(["z(hall x(a b))"])
	expect(_has(t.problems(), "room c is in no level tree"))
	t.levels = PackedStringArray(["z(hall x(a b c a))"])
	expect(_has(t.problems(), "in the trees twice"))
	t.levels = PackedStringArray(["z(hall x(a b c ghost))"])
	expect(_has(t.problems(), "names ghost, not a room"))


func test_a_narrow_door_fails_the_suited_diver() -> void:
	var t: LayoutTemplate = _small()
	t.doors[3].width_m = 0.8
	expect(_has(t.problems(), "a suited diver needs"))


func test_a_level_of_four_rooms_needs_a_loop() -> void:
	var t: LayoutTemplate = _small()
	t.doors.remove_at(2)
	expect(_has(t.problems(), "no loop"))


func test_a_door_between_zones_is_watertight() -> void:
	var t: LayoutTemplate = _small()
	t.room(&"c").zone = &"flooded"
	expect(_has(t.problems(), "joins zones"))
	t.doors[3].kind = &"watertight"
	expect_eq(t.problems(), PackedStringArray())


func test_a_sealed_room_has_only_watertight_doors() -> void:
	var t: LayoutTemplate = _small()
	t.room(&"c").needs.append(&"sealed")
	expect(_has(t.problems(), "opens the sealed room c"))


func test_an_anchor_behind_a_powered_door_fails_the_dark_start() -> void:
	var t: LayoutTemplate = _small()
	t.room(&"c").anchors.append(&"power_restart")
	t.doors[3].kind = &"powered"
	expect(_has(t.problems(), "without a powered door"))


func test_the_refuge_must_carry_to_a_port() -> void:
	var t: LayoutTemplate = _small()
	t.doors[1].width_m = 1.0
	t.doors[2].width_m = 1.0
	expect(_has(t.problems(), "survivors in b cannot be carried"))


func test_passages_and_dorms_keep_their_floor() -> void:
	var t: LayoutTemplate = _small()
	t.room(&"hall").min_cells = Vector2i(12, 3)
	expect(_has(t.problems(), "passage hall can be under"))
	t = _small()
	t.room(&"a").bunks = 4
	expect(_has(t.problems(), "for 4 bunks"))


func test_levels_join_by_stair_or_hatch_only() -> void:
	var t: LayoutTemplate = _small()
	t.levels.append("x(up down)")
	t.rooms.append(_room("up", Vector2i(6, 12), Vector2i(20, 20), {"level": 1, "passage": true}))
	t.rooms.append(_room("down", Vector2i(6, 12), Vector2i(20, 20), {"level": 1}))
	t.doors.append(_door("up", "down"))
	t.doors.append(_door("hall", "up", &"manual"))
	expect(_has(t.problems(), "so it is a stair (open) or a hatch"))
	t.doors[5].kind = &"open"
	expect_eq(t.problems(), PackedStringArray())


# --- arrangement in a shell ------------------------------------------------------------------------------------

func _expect_sound(a: LayoutFit.Arrangement) -> void:
	var t: LayoutTemplate = a.template
	var inner: Vector2i = a.structure.interior_cells()
	expect_eq(a.rects.size(), t.rooms.size(), "%s in %s: every room placed" % [t.id, a.structure.id])
	var area: Dictionary = {}
	for r: RoomSpec in t.rooms:
		var rect: Rect2i = a.rects[r.id]
		expect(Rect2i(Vector2i.ZERO, inner).encloses(rect), "%s inside" % r.id)
		expect(rect.size.x >= r.min_cells.x and rect.size.x <= r.max_cells.x, "%s width in range" % r.id)
		expect(rect.size.y >= r.min_cells.y and rect.size.y <= r.max_cells.y, "%s depth in range" % r.id)
		area[r.level] = area.get(r.level, 0) + rect.get_area()
		for o: RoomSpec in t.rooms:
			if o != r and o.level == r.level:
				expect(not rect.intersects(a.rects[o.id]), "%s overlaps %s" % [r.id, o.id])
	for level: int in t.levels.size():
		expect_eq(area[level], inner.x * inner.y, "level %d tiled" % level)
	for d: DoorSpec in t.doors:
		if t.room(d.a).level == t.room(d.b).level:
			expect(not LayoutFit.shared_wall(a.rects[d.a], a.rects[d.b]).is_empty(), "door %s-%s" % [d.a, d.b])


func test_the_small_template_tiles_the_shell() -> void:
	var a: LayoutFit.Arrangement = LayoutFit.arrange(_small(), _shell())
	expect(a.ok(), str(a.problems))
	_expect_sound(a)
	expect_eq(a.rects[&"hall"].position, Vector2i.ZERO)


func test_a_port_at_a_room_that_is_not_a_port_room_does_not_fit() -> void:
	var t: LayoutTemplate = _small()
	t.levels = PackedStringArray(["z(x(a b c) hall)"])
	t.room(&"c").needs.clear()
	var a: LayoutFit.Arrangement = LayoutFit.arrange(t, _shell())
	expect(not a.ok())
	expect(a.problems[0].contains("port t_front meets"), str(a.problems))


func test_a_port_at_a_corner_does_not_fit() -> void:
	var a: LayoutFit.Arrangement = LayoutFit.arrange(_small(), _shell(3))
	expect(not a.ok())
	expect(a.problems[0].contains("at a corner of hall"), str(a.problems))


func test_shells_that_differ_from_the_template_do_not_fit() -> void:
	var s: StructureDef = _shell()
	s.levels = 2
	expect(_has(LayoutFit.fits(_small(), s), "1 levels in a shell of 2"))
	s = _shell()
	s.level_height_m = 2.2
	expect(_has(LayoutFit.fits(_small(), s), "headroom"))
	s = _shell()
	s.size_cells = Vector2i(60, 20)
	expect(_has(LayoutFit.fits(_small(), s), "the interior is 56 by 16"))


func test_seeds_vary_the_room_sizes_and_stay_sound() -> void:
	var t: LayoutTemplate = LIBRARY.layout(&"habitat_two_shift")
	var s: StructureDef = LIBRARY.structure(&"habitat_block")
	var seen: Dictionary = {}
	for i: int in 8:
		var a: LayoutFit.Arrangement = LayoutFit.for_load(t, s, i)
		expect(a.ok())
		_expect_sound(a)
		seen[str(a.rects)] = true
		expect_eq(str(LayoutFit.for_load(t, s, i).rects), str(a.rects), "seed %d repeats" % i)
	expect(seen.size() > 2, "only %d arrangements from 8 seeds" % seen.size())


func test_the_stair_lands_under_its_head() -> void:
	var t: LayoutTemplate = LIBRARY.layout(&"habitat_two_shift")
	for id: StringName in [&"habitat_block", &"habitat_terrace"]:
		var a: LayoutFit.Arrangement = LayoutFit.arrange(t, LIBRARY.structure(id))
		var over: Rect2i = a.rects[&"stair"].intersection(a.rects[&"stair_head"])
		expect(mini(over.size.x, over.size.y) >= 4 and maxi(over.size.x, over.size.y) >= 6, str(id))


# --- the fit table ---------------------------------------------------------------------------------------------

func test_the_library_fit_table_is_up_to_date() -> void:
	for s: StructureDef in LIBRARY.structures:
		var fits: Array[StringName] = []
		for t: LayoutTemplate in LIBRARY.layouts:
			if t.kind == s.kind:
				var a: LayoutFit.Arrangement = LayoutFit.arrange(t, s)
				if a.ok():
					fits.append(t.id)
					_expect_sound(a)
		expect_eq(s.layouts, fits, "%s: run tools/station_fit.gd -- --write" % s.id)
		expect(not fits.is_empty(), "%s fits no template" % s.id)


func test_the_fit_table_leaves_out_a_pair_that_does_not_fit() -> void:
	expect(not LIBRARY.structure(&"dock_arm").layouts.has(&"dock_suit_store"))
	expect(LIBRARY.structure(&"dock_pier").layouts.has(&"dock_suit_store"))


func test_the_siter_picks_a_fitting_layout_by_seed_and_slot() -> void:
	var s: StructureDef = LIBRARY.structure(&"habitat_block")
	var picks: Dictionary = {}
	for i: int in 16:
		var pick: StringName = StationSiter.pick_layout(s, &"habitat_1", i)
		expect(s.layouts.has(pick))
		expect_eq(StationSiter.pick_layout(s, &"habitat_1", i), pick)
		picks[pick] = true
	expect_eq(picks.size(), 2, "both habitat layouts are used")
	expect_eq(StationSiter.pick_layout(StructureDef.new(), &"x", 1), &"")
