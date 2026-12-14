extends TestCase
## Generated stations, step 5 (M32.5): routing tunnels between placed structures on flat synthetic ground. Facing
## sockets in line join straight; offset ones bend by 45 or 90 degrees with a run between bends; a structure in the
## way is gone round; a rise is ramped, then shafted, and refused past the tallest shaft. The routes go into the
## program, which checks them, and into the late pads as cuts.

const LIBRARY: StructureLibrary = preload("res://assets/station_gen/library.tres")
const SITING: SitingRules = preload("res://assets/station_gen/siting.tres")

const GROUND_Y: float = -101.0
const FLOOR_Y: float = -100.0


func _kit() -> TunnelKit:
	return SITING.kit()


func _spot(slot: StringName, structure: StringName, c: Vector2, turns: int = 0, floor_y: float = FLOOR_Y) -> StationSiter.Spot:
	var s: StationSiter.Spot = StationSiter.Spot.new()
	s.slot = slot
	s.def = LIBRARY.structure(structure)
	s.kind = s.def.kind
	s.centre = c
	s.turns = turns
	s.rect = StationSiter.footprint_rect(s.def, c, turns)
	s.base_y = floor_y
	return s


func _router(spots: Array[StationSiter.Spot]) -> TunnelRouter:
	var ground: TerrainGrid = TerrainGrid.create(40, 40, 10.0, GROUND_Y)
	return TunnelRouter.make(_kit(), ground, Vector2(30.0, 0.0), 80.0, spots, SITING)


## A habitat at the origin and a lab whose left socket stands [param gap] m east of the habitat's right one and
## [param offset] m south of it.
func _pair(gap: float, offset: float = 0.0, lab_floor: float = FLOOR_Y) -> Array[StationSiter.Spot]:
	return [_spot(&"habitat_1", &"habitat_block", Vector2.ZERO),
		_spot(&"lab_1", &"lab_block", Vector2(14.0 + gap + 9.0, offset), 0, lab_floor)]


## The route as a program tunnel, in a program holding [param spots].
func _program(spots: Array[StationSiter.Spot], routes: Array[TunnelRouter.Route]) -> StationProgram:
	var p: StationProgram = StationProgram.new()
	for s: StationSiter.Spot in spots:
		var placed: StationProgram.Placed = StationProgram.Placed.new()
		placed.slot = s.slot
		placed.structure = s.def.id
		placed.cell = Vector2i((s.centre / StationProgram.GRID_M).round())
		placed.base_cm = roundi(s.base_y * 100.0)
		placed.turns = s.turns
		p.structures.append(placed)
	for r: TunnelRouter.Route in routes:
		var t: StationProgram.Tunnel = StationProgram.Tunnel.new()
		t.a_slot = r.a_slot
		t.a_socket = r.a_socket
		t.b_slot = r.b_slot
		t.b_socket = r.b_socket
		for k: int in range(r.cells.size()):
			t.path.append(r.cells[k].x)
			t.path.append(r.cells[k].y)
			t.floors_cm.append(roundi(r.floors[k] * 100.0))
		p.tunnels.append(t)
	return p


## Runs between bends: every straight but the ports' at least the kit's minimum.
func _runs(r: TunnelRouter.Route) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	var pts: PackedVector2Array = r.points()
	for i: int in range(1, pts.size()):
		if pts[i] != pts[i - 1]:
			out.append(pts[i].distance_to(pts[i - 1]))
	return out


func test_shipped_kit_is_sound() -> void:
	expect_eq(_kit().problems(), PackedStringArray(), "the shipped kit")
	var bad: TunnelKit = TunnelKit.new()
	bad.port_run_m = 1.0
	bad.min_run_m = 0.75
	expect_eq(bad.problems().size(), 2, "a port inside the wall and a run off the grid: %s" % bad.problems())


func test_facing_sockets_in_line_join_straight() -> void:
	var spots: Array[StationSiter.Spot] = _pair(10.0)
	var router: TunnelRouter = _router(spots)
	var r: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 40.0)
	expect(r != null, "routed: %s" % router.reason)
	if r == null:
		return
	expect_eq([r.a_socket, r.b_socket], [&"t_right", &"t_left"], "the facing sockets")
	expect_eq(r.bends, 0, "no bends")
	expect_near(r.length_m, 10.0, 0.01, "socket to socket")
	expect_eq(r.points()[0], Vector2(14.0, 0.0), "starts on the habitat's socket")
	expect_eq(r.points()[r.points().size() - 1], Vector2(24.0, 0.0), "ends on the lab's socket")
	for f: float in r.floors:
		expect_near(f, FLOOR_Y, 0.001, "level between two equal floors")
	expect_eq(_program(spots, router.routes).problems(LIBRARY), PackedStringArray(), "program problems")


func test_offset_sockets_bend_with_runs_between() -> void:
	var spots: Array[StationSiter.Spot] = _pair(16.0, 9.0)
	var router: TunnelRouter = _router(spots)
	var r: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 40.0)
	expect(r != null, "routed: %s" % router.reason)
	if r == null:
		return
	expect(r.bends >= 2 and r.bends <= _kit().max_bends, "bends: %d" % r.bends)
	var runs: PackedFloat32Array = _runs(r)
	for i: int in range(1, runs.size() - 1):
		expect(runs[i] >= _kit().min_run_m - 0.01, "a run of %.2f m between bends" % runs[i])
	expect(runs[0] >= _kit().port_run_m - 0.01 and runs[runs.size() - 1] >= _kit().port_run_m - 0.01, "straight out of each port")
	expect_eq(_program(spots, router.routes).problems(LIBRARY), PackedStringArray(), "eight directions, bends of 90 or less")
	var again: TunnelRouter = _router(_pair(16.0, 9.0))
	expect_eq(again.link(&"habitat_1", &"lab_1", 40.0).cells, r.cells, "same inputs, same route")


func test_a_structure_in_the_way_is_gone_round() -> void:
	var spots: Array[StationSiter.Spot] = _pair(36.0)
	spots.append(_spot(&"maintenance_1", &"maintenance_hall", Vector2(32.0, 0.0)))
	var router: TunnelRouter = _router(spots)
	var r: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 60.0)
	expect(r != null, "routed: %s" % router.reason)
	if r == null:
		return
	var keep: Rect2 = spots[2].rect.grow(_kit().width_m * 0.5 + _kit().keep_out_m)
	var pts: PackedVector2Array = r.points()
	for i: int in range(1, pts.size()):
		for k: int in range(21):
			var p: Vector2 = pts[i - 1].lerp(pts[i], k / 20.0)
			expect(not keep.has_point(p), "clear of the hall at %s" % p)
	expect(r.length_m > 36.0, "longer than straight: %.1f" % r.length_m)
	var second: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 60.0)
	if second != null:
		expect(second.a_socket != r.a_socket and second.b_socket != r.b_socket, "a socket joins one tunnel")


func test_a_rise_ramps_then_shafts_then_is_refused() -> void:
	var router: TunnelRouter = _router(_pair(30.0, 0.0, FLOOR_Y + 2.0))
	var r: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 40.0)
	expect(r != null and is_zero_approx(r.shaft_m), "a 2 m rise over 26 m is a ramp: %s" % router.reason)
	if r != null:
		for i: int in range(1, r.cells.size()):
			var run: float = (Vector2(r.cells[i] - r.cells[i - 1]) * StationProgram.GRID_M).length()
			if run > 0.0:
				expect(absf(r.floors[i] - r.floors[i - 1]) / run <= _kit().max_slope + 0.001, "no steeper than the kit")
	router = _router(_pair(30.0, 0.0, FLOOR_Y + 6.0))
	r = router.link(&"habitat_1", &"lab_1", 40.0)
	expect(r != null, "a 6 m rise: %s" % router.reason)
	if r != null:
		expect_near(r.shaft_m, 6.0 - (26.0 - _kit().shaft_length_m) * _kit().max_slope, 0.01, "the ramp's shortfall in a shaft, which takes its own length of the straight")
		var p: StationProgram = _program(_pair(30.0, 0.0, FLOOR_Y + 6.0), router.routes)
		expect_eq(p.problems(LIBRARY), PackedStringArray(), "a shaft is a waypoint given twice")
		expect_eq(p.tunnels[0].shafts().size(), 1, "one shaft")
		expect_near(p.tunnels[0].length_m(), r.length_m, 0.02, "the program's length counts the shaft")
	router = _router(_pair(10.0, 0.0, FLOOR_Y + 3.0 + _kit().shaft_max_m))
	expect(router.link(&"habitat_1", &"lab_1", 40.0) == null, "past the tallest shaft")
	expect(router.reason.contains("too steep"), "why: %s" % router.reason)


func test_tunnels_are_cut_into_the_ground() -> void:
	var spots: Array[StationSiter.Spot] = _pair(16.0, 9.0)
	var router: TunnelRouter = _router(spots)
	router.link(&"habitat_1", &"lab_1", 40.0)
	var p: StationProgram = _program(spots, router.routes)
	var stamps: Array[TerrainStamp] = StationPads.stamps(p, LIBRARY, SITING)
	var cuts: Array[TerrainStamp] = StationPads.tunnel_stamps(p.tunnels[0], _kit(), SITING.pad_blend_m)
	expect_eq(stamps.size(), 2 + cuts.size(), "a stamp per structure, then the tunnel's cuts")
	var pts: PackedVector2Array = p.tunnels[0].points()
	for st: TerrainStamp in cuts:
		expect(not st.fill, "a tunnel only cuts")
		expect_near(st.level, FLOOR_Y - _kit().clearance_m, 0.001, "to the clearance below a level floor")
	for i: int in range(1, pts.size()):
		var mid: Vector2 = pts[i - 1].lerp(pts[i], 0.5)
		var covered: bool = false
		for st: TerrainStamp in cuts:
			covered = covered or st.rect.has_point(mid)
		expect(covered, "the run's middle at %s is cut" % mid)
