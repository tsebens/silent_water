extends TestCase
## Generated stations, step 5 (M32.5, rules M32.18): routing tunnels between placed structures on synthetic ground by
## the kit's physical rules. Facing sockets in line join straight; offset ones curve, never tighter than the turn
## radius, straight out of each port; a structure in the way is gone round; a rise is ramped, then shafted (never less
## than the shortest shaft), and refused past the tallest; a tunnel sinks into sediment but not into rock. The routes go
## into the program, which checks them, and into the late pads as cuts. A cliff at a port takes a shaft at the port.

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


## A router over flat ground at GROUND_Y, with a rise to [param ridge_y] for x 25 to 35 m (ramping to it over 10 m
## either side) when given, and sediment [param sediment_m] thick everywhere when given.
func _router(spots: Array[StationSiter.Spot], ridge_y: float = NAN, sediment_m: float = -1.0) -> TunnelRouter:
	var ground: TerrainGrid = TerrainGrid.create(40, 40, 10.0, GROUND_Y)
	if not is_nan(ridge_y):
		for i: int in [22, 23]:
			for j: int in range(14, 26):
				ground.set_cell(i, j, ridge_y)
	var sediment: TerrainGrid = TerrainGrid.create(40, 40, 10.0, sediment_m) if sediment_m >= 0.0 else null
	return TunnelRouter.make(_kit(), ground, Vector2(30.0, 0.0), 80.0, spots, SITING, sediment)


## A habitat at the origin and a lab whose left socket stands [param gap] m east of the habitat's right one and
## [param offset] m south of it.
func _pair(gap: float, offset: float = 0.0, lab_floor: float = FLOOR_Y) -> Array[StationSiter.Spot]:
	return [_spot(&"habitat_1", &"habitat_block", Vector2.ZERO),
		_spot(&"lab_1", &"lab_block", Vector2(14.0 + gap + 9.0, offset), 0, lab_floor)]


## The routes as program tunnels, in a program holding [param spots].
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
		t.set_geometry(r.vertices, r.radius, r.knots)
		p.tunnels.append(t)
	return p


## Every curve of [param path] is at the kit's radius, and the first and last pieces are straights at least the port
## run long.
func _expect_physical(path: TunnelPath, what: String) -> void:
	expect_eq(path.problem, "", "%s rounds at its radius" % what)
	expect(path.steepest() <= _kit().max_slope + 0.002, "%s no steeper than the kit: %.3f" % [what, path.steepest()])
	if path.pieces.is_empty():
		return
	var first: TunnelPath.Piece = path.pieces[0]
	var last: TunnelPath.Piece = path.pieces[path.pieces.size() - 1]
	expect(not first.arc and first.length >= _kit().port_run_m - 0.05, "%s leaves its port straight" % what)
	expect(not last.arc and last.length >= _kit().port_run_m - 0.05, "%s enters its port straight" % what)
	for piece: TunnelPath.Piece in path.pieces:
		if piece.arc:
			expect_near(piece.length / piece.sweep, _kit().turn_radius_m, 0.01, "%s curves at the turn radius" % what)
	for sh: Array in path.shafts():
		var h: float = float(sh[2]) - float(sh[1])
		expect(h >= _kit().shaft_min_m - 0.01 and h <= _kit().shaft_max_m + 0.01, "%s: a %.2f m shaft" % [what, h])


func test_shipped_kit_is_sound() -> void:
	expect_eq(_kit().problems(), PackedStringArray(), "the shipped kit")
	var bad: TunnelKit = TunnelKit.new()
	bad.turn_radius_m = 1.0
	bad.shaft_min_m = 12.0
	expect_eq(bad.problems().size(), 2, "a turn tighter than the tunnel and a shaft range upside down: %s" % bad.problems())
	expect_near(_kit().sink(5.0), _kit().sink_soft_m, 0.001, "deep sediment: the most a tunnel sinks")
	expect_near(_kit().sink(0.0), _kit().sink_rock_m, 0.001, "bare rock: a little")


func test_facing_sockets_in_line_join_straight() -> void:
	var spots: Array[StationSiter.Spot] = _pair(10.0)
	var router: TunnelRouter = _router(spots)
	var r: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 40.0)
	expect(r != null, "routed: %s" % router.reason)
	if r == null:
		return
	expect_eq([r.a_socket, r.b_socket], [&"t_right", &"t_left"], "the facing sockets")
	expect_eq(r.vertices, PackedVector2Array([Vector2(14.0, 0.0), Vector2(24.0, 0.0)]), "socket to socket, no corner")
	expect_near(r.length_m, 10.0, 0.01, "socket to socket")
	for k: Vector2 in r.knots:
		expect_near(k.y, FLOOR_Y, 0.001, "level between two equal floors")
	_expect_physical(r.path(), "the straight")
	expect_eq(_program(spots, router.routes).problems(LIBRARY), PackedStringArray(), "program problems")


func test_offset_sockets_curve_at_the_turn_radius() -> void:
	var spots: Array[StationSiter.Spot] = _pair(16.0, 9.0)
	var router: TunnelRouter = _router(spots)
	var r: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 40.0)
	expect(r != null, "routed: %s" % router.reason)
	if r == null:
		return
	var path: TunnelPath = r.path()
	var curves: int = 0
	for piece: TunnelPath.Piece in path.pieces:
		curves += 1 if piece.arc else 0
	expect(curves >= 2, "an offset needs two curves: %d" % curves)
	_expect_physical(path, "the offset route")
	var p: StationProgram = _program(spots, router.routes)
	expect_eq(p.problems(LIBRARY), PackedStringArray(), "program problems")
	_expect_physical(p.tunnels[0].path(), "the program's route")
	var again: TunnelRouter = _router(_pair(16.0, 9.0))
	expect_eq(again.link(&"habitat_1", &"lab_1", 40.0).vertices, r.vertices, "same inputs, same route")


func test_a_structure_in_the_way_is_gone_round() -> void:
	var spots: Array[StationSiter.Spot] = _pair(36.0)
	spots.append(_spot(&"maintenance_1", &"maintenance_hall", Vector2(32.0, 0.0)))
	var router: TunnelRouter = _router(spots)
	var r: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 60.0)
	expect(r != null, "routed: %s" % router.reason)
	if r == null:
		return
	var keep: Rect2 = spots[2].rect.grow(_kit().width_m * 0.5 + _kit().keep_out_m - 0.05)
	for q: Vector2 in r.path().sampled(0.25):
		expect(not keep.has_point(q), "clear of the hall at %s" % q)
	expect(r.length_m > 36.0, "longer than straight: %.1f" % r.length_m)
	_expect_physical(r.path(), "the way round")
	var second: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 60.0)
	if second != null:
		expect(second.a_socket != r.a_socket and second.b_socket != r.b_socket, "a socket joins one tunnel")


func test_a_rise_ramps_then_shafts_then_is_refused() -> void:
	var router: TunnelRouter = _router(_pair(30.0, 0.0, FLOOR_Y + 2.0))
	var r: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 40.0)
	expect(r != null and is_zero_approx(r.shaft_m), "a 2 m rise over 26 m is a ramp: %s" % router.reason)
	if r != null:
		_expect_physical(r.path(), "the ramp")
	router = _router(_pair(30.0, 0.0, FLOOR_Y + 6.0))
	r = router.link(&"habitat_1", &"lab_1", 40.0)
	expect(r != null, "a 6 m rise: %s" % router.reason)
	if r != null:
		expect_near(r.shaft_m, _kit().shaft_min_m, 0.01, "a ramp makes most of it: the shortest shaft takes the rest")
		_expect_physical(r.path(), "the shaft route")
		var p: StationProgram = _program(_pair(30.0, 0.0, FLOOR_Y + 6.0), router.routes)
		expect_eq(p.problems(LIBRARY), PackedStringArray(), "a shaft is two knots at one distance")
		expect_eq(p.tunnels[0].shafts().size(), 1, "one shaft")
		expect_near(p.tunnels[0].length_m(), r.length_m, 0.05, "the program's length counts the shaft")
	router = _router(_pair(10.0, 0.0, FLOOR_Y + 3.0 + _kit().shaft_max_m))
	expect(router.link(&"habitat_1", &"lab_1", 40.0) == null, "past the tallest shaft")
	expect(router.reason.contains("too steep"), "why: %s" % router.reason)


func test_a_tunnel_sinks_into_sediment_but_climbs_over_rock() -> void:
	# A ridge half a metre above the floor between the ports: a level slab would be buried 0.9 m in it.
	var high: float = FLOOR_Y + 0.5
	var soft: TunnelRouter = _router(_pair(30.0), high, 3.0)
	var r: TunnelRouter.Route = soft.link(&"habitat_1", &"lab_1", 40.0)
	expect(r != null, "routed through sediment: %s" % soft.reason)
	if r != null:
		expect_eq(r.knots, PackedVector2Array([Vector2(0.0, FLOOR_Y), Vector2(r.length_m, FLOOR_Y)]),
				"sunk level into the sediment")
	var rock: TunnelRouter = _router(_pair(30.0), high)
	r = rock.link(&"habitat_1", &"lab_1", 40.0)
	expect(r != null, "routed over rock: %s" % rock.reason)
	if r != null:
		var top: float = -INF
		for k: Vector2 in r.knots:
			top = maxf(top, k.y)
		expect(top >= _kit().floor_low(high, 0.0) - 0.001, "rises to sink no more than rock allows: %.2f" % top)
		_expect_physical(r.path(), "the climb over rock")


func test_tunnels_are_cut_into_the_ground() -> void:
	var spots: Array[StationSiter.Spot] = _pair(16.0, 9.0)
	var router: TunnelRouter = _router(spots)
	router.link(&"habitat_1", &"lab_1", 40.0)
	var p: StationProgram = _program(spots, router.routes)
	var stamps: Array[TerrainStamp] = StationPads.stamps(p, LIBRARY, SITING)
	var cuts: Array[TerrainStamp] = StationPads.tunnel_stamps(p.tunnels[0], _kit(), SITING.pad_blend_m)
	expect_eq(stamps.size(), 2 + cuts.size(), "a stamp per structure, then the tunnel's cuts")
	for st: TerrainStamp in cuts:
		expect(not st.fill, "a tunnel only cuts")
		expect_near(st.level, FLOOR_Y - _kit().slab_m, 0.001, "to the underside of a level floor")
	for q: Vector2 in p.tunnels[0].path().sampled(1.0):
		var covered: bool = false
		for st: TerrainStamp in cuts:
			covered = covered or st.rect.has_point(q)
		expect(covered, "the centre line at %s is cut" % q)


## Rock rising 5 m just past a port, too steep to ramp out of, with the far port round a corner: the shaft has to stand
## at the near port, so the plan is made again with a longer straight out of it (#2474).
func test_a_cliff_at_a_port_takes_a_shaft_at_the_port() -> void:
	var spots: Array[StationSiter.Spot] = _pair(16.0, 9.0, FLOOR_Y + 5.0)
	var ground: TerrainGrid = TerrainGrid.create(200, 200, 1.0, GROUND_Y)
	for j: int in range(200):
		for i: int in range(200):
			if ground.cell_to_world(i, j).x >= 18.0:
				ground.set_cell(i, j, GROUND_Y + 5.0)
	var router: TunnelRouter = TunnelRouter.make(_kit(), ground, Vector2(30.0, 0.0), 80.0, spots, SITING)
	var r: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 60.0)
	expect(r != null, "routed: %s" % router.reason)
	if r == null:
		return
	var path: TunnelPath = r.path()
	_expect_physical(path, "the cliff route")
	expect(r.shaft_m >= _kit().shaft_min_m - 0.01, "a shaft takes the cliff: %.2f m" % r.shaft_m)
	var shafts: Array = path.shafts()
	expect_eq(shafts.size(), 1, "one shaft")
	if shafts.size() == 1:
		expect(float(shafts[0][0]) < _kit().shaft_run_m(), "at the port: %.1f m out" % float(shafts[0][0]))
	var run: float = path.pieces[0].length
	expect(run >= _kit().shaft_run_m() - 0.01, "the port's run is long enough for it: %.1f" % run)
	expect_eq(_program(spots, router.routes).problems(LIBRARY), PackedStringArray(), "program problems")
