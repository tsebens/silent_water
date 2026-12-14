extends TestCase
## Generated stations, step 15 (M32.15): a routed tunnel built from the tunnel kit's pieces. A straight joins its
## collars with runs; a bend's piece stands on its vertex with the runs cut back by its setback; a rise is a sheared
## run whose floor follows the program's; a shaft has its ladder; stilts stand where the ground falls away; and the
## generated pieces agree with the kit the router plans with.

const LIBRARY: StructureLibrary = preload("res://assets/station_gen/library.tres")
const SITING: SitingRules = preload("res://assets/station_gen/siting.tres")
const COMPONENT: String = "res://assets/models/facility_parts/tunnel_kit/component.yaml"

const GROUND_Y: float = -101.0
const FLOOR_Y: float = -100.0


func _kit() -> TunnelKit:
	return SITING.kit()


func _spot(slot: StringName, structure: StringName, c: Vector2, floor_y: float = FLOOR_Y) -> StationSiter.Spot:
	var s: StationSiter.Spot = StationSiter.Spot.new()
	s.slot = slot
	s.def = LIBRARY.structure(structure)
	s.kind = s.def.kind
	s.centre = c
	s.rect = StationSiter.footprint_rect(s.def, c, 0)
	s.base_y = floor_y
	return s


## A routed tunnel between a habitat and a lab [param gap] m east and [param offset] m south, its floor
## [param rise] m up.
func _tunnel(gap: float, offset: float = 0.0, rise: float = 0.0) -> StationProgram.Tunnel:
	var spots: Array[StationSiter.Spot] = [_spot(&"habitat_1", &"habitat_block", Vector2.ZERO),
		_spot(&"lab_1", &"lab_block", Vector2(14.0 + gap + 9.0, offset), FLOOR_Y + rise)]
	var ground: TerrainGrid = TerrainGrid.create(40, 40, 10.0, GROUND_Y)
	var router: TunnelRouter = TunnelRouter.make(_kit(), ground, Vector2(30.0, 0.0), 80.0, spots, SITING)
	var r: TunnelRouter.Route = router.link(&"habitat_1", &"lab_1", 40.0)
	expect(r != null, "routed: %s" % router.reason)
	var t: StationProgram.Tunnel = StationProgram.Tunnel.new()
	t.a_slot = &"habitat_1"
	t.b_slot = &"lab_1"
	if r != null:
		for k: int in range(r.cells.size()):
			t.path.append(r.cells[k].x)
			t.path.append(r.cells[k].y)
			t.floors_cm.append(roundi(r.floors[k] * 100.0))
	return t


func _pieces(root: Node, prefix: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for n: Node in root.get_children():
		if String(n.name).begins_with(prefix):
			out.append(n as Node3D)
	return out


## Plan length laid as run pieces (m).
func _run_length(root: Node) -> float:
	var total: float = 0.0
	for n: Node3D in _pieces(root, "Run"):
		total += Vector2(n.transform.basis.z.x, n.transform.basis.z.z).length()
	return total


func test_the_pieces_match_the_kit() -> void:
	var text: String = FileAccess.get_file_as_string(COMPONENT)
	for deg: int in [45, 90]:
		var m: RegExMatch = RegEx.create_from_string("'?%d'?: ([0-9.]+)" % deg).search(text)
		expect(m != null, "the catalogue entry records the %d degree setback" % deg)
		if m != null:
			expect_near(float(m.get_string(1)) / 1000.0, _kit().setback(1 if deg == 45 else 2), 0.001,
				"the %d degree bend piece is as long as the kit's setback" % deg)
	var w: RegExMatch = RegEx.create_from_string("\\n\\s+width: ([0-9.]+)").search(text)
	expect(w != null and is_equal_approx(float(w.get_string(1)) / 1000.0, _kit().width_m), "the ribs are the kit's width")
	for piece: String in ["run", "rib", "frame", "bend_45", "bend_90", "collar", "stilt", "shaft_door", "shaft_panel",
			"shaft_slab"]:
		expect(TunnelBuilder.scene(piece) != null, "the kit has a %s" % piece)


func test_a_straight_joins_its_collars_with_runs() -> void:
	var t: StationProgram.Tunnel = _tunnel(30.0)
	var root: Node3D = TunnelBuilder.build(t, _kit())
	var pts: PackedVector2Array = t.points()
	expect_eq(_pieces(root, "Collar").size(), 2, "a collar at each socket")
	expect_eq(_pieces(root, "Bend").size(), 0, "no bends")
	expect_near(_run_length(root), pts[0].distance_to(pts[pts.size() - 1]), 0.01, "runs cover the whole length")
	var ribs: Array[Node3D] = _pieces(root, "Rib")
	expect(ribs.size() >= ceili(30.0 / TunnelBuilder.RIB_EVERY_M) - 1, "ribs at most every %.0f m, none in a collar" % TunnelBuilder.RIB_EVERY_M)
	ribs.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.position.x < b.position.x)
	for i: int in range(1, ribs.size()):
		expect(ribs[i].position.distance_to(ribs[i - 1].position) <= TunnelBuilder.RIB_EVERY_M + 0.01, "rib spacing")
	expect(_pieces(root, "Frame").size() > 0, "frames between ribs")
	expect_eq(_pieces(root, "Stilt").size(), 0, "no ground given, no stilts")
	root.free()


func test_a_bend_stands_on_its_vertex_and_cuts_back_the_runs() -> void:
	var t: StationProgram.Tunnel = _tunnel(16.0, 9.0)
	var root: Node3D = TunnelBuilder.build(t, _kit())
	var pts: PackedVector2Array = t.points()
	var bends: Array[Node3D] = _pieces(root, "Bend")
	var expected: float = 0.0
	var vertices: int = 0
	for i: int in range(1, pts.size() - 1):
		var turn: int = t.turn_at(i)
		if turn > 0:
			vertices += 1
			expected += 2.0 * _kit().setback(turn)
			var found: bool = false
			for b: Node3D in bends:
				found = found or Vector2(b.position.x, b.position.z).distance_to(pts[i]) < 0.01
			expect(found, "a bend piece on the vertex at %s" % pts[i])
	expect(vertices > 0, "the offset makes the route bend")
	expect_eq(bends.size(), vertices, "one piece per bend")
	var plan: float = 0.0
	for i: int in range(1, pts.size()):
		plan += pts[i].distance_to(pts[i - 1])
	expect_near(_run_length(root) + expected, plan, 0.01, "runs plus the bends' setbacks make the whole route")
	root.free()


func test_a_ramp_follows_the_programs_floor() -> void:
	var t: StationProgram.Tunnel = _tunnel(16.0, 9.0, 2.0)
	var kit: TunnelKit = _kit()
	var slopes: PackedFloat32Array = PackedFloat32Array()
	for r: int in range(t.runs().size()):
		var knots: PackedVector2Array = t.run_floor(r, kit)
		for k: int in range(1, knots.size()):
			var span: float = knots[k].x - knots[k - 1].x
			var dy: float = knots[k].y - knots[k - 1].y
			if span > 0.1 and absf(dy) > 0.005:
				slopes.append(dy / span)
	expect(slopes.size() > 0, "a 2 m rise ramps")
	for s: float in slopes:
		expect(absf(s) <= kit.max_slope + 0.002, "no steeper than the kit: %.3f" % s)
		expect_near(s, slopes[0], 0.004, "one slope over the whole tunnel, as the router ramps it")
	var root: Node3D = TunnelBuilder.build(t, kit)
	var climbed: float = 0.0
	for n: Node3D in _pieces(root, "Run"):
		var z: Vector3 = n.transform.basis.z
		expect(is_zero_approx(n.transform.basis.y.x) and is_zero_approx(n.transform.basis.y.z), "a run is sheared, not tilted")
		expect(absf(z.y) / Vector2(z.x, z.z).length() <= kit.max_slope + 0.002, "a run's slope is within the kit's")
		climbed -= z.y
	for s: Node3D in _pieces(root, "Shaft"):
		climbed += (s.get_node(^"Ladder") as Ladder).climb_path()[-1].y
	expect_near(climbed, (t.floors_cm[t.floors_cm.size() - 1] - t.floors_cm[0]) / 100.0, 0.02,
		"the runs and any shaft climb the rise")
	root.free()


func test_a_shaft_has_its_ladder() -> void:
	var t: StationProgram.Tunnel = _tunnel(30.0, 0.0, 6.0)
	expect_eq(t.shafts().size(), 1, "a 6 m rise needs a shaft")
	var root: Node3D = TunnelBuilder.build(t, _kit())
	var shafts: Array[Node3D] = _pieces(root, "Shaft")
	expect_eq(shafts.size(), 1, "the shaft is built")
	if shafts.size() == 1:
		var ladder: Ladder = shafts[0].get_node_or_null(^"Ladder") as Ladder
		expect(ladder != null, "with a ladder")
		var i: int = 0
		var pts: PackedVector2Array = t.points()
		while pts[i] != pts[i + 1]:
			i += 1
		var rise: float = absi(t.floors_cm[i + 1] - t.floors_cm[i]) / 100.0
		if ladder != null:
			expect_eq(ladder.rungs, Ladder.rungs_for_rise(rise), "rungs for the rise")
			var path: PackedVector3Array = ladder.climb_path()
			var top: Vector3 = ladder.global_transform * path[path.size() - 1] if ladder.is_inside_tree() else \
				shafts[0].transform * ladder.transform * path[path.size() - 1]
			expect_near(top.y, maxf(t.floors_cm[i], t.floors_cm[i + 1]) / 100.0, 0.01, "the climb ends on the upper floor")
		expect_eq(_pieces(shafts[0], "ShaftDoor").size(), 2, "a doorway at each floor")
	root.free()


func test_stilts_stand_where_the_ground_falls_away() -> void:
	var t: StationProgram.Tunnel = _tunnel(30.0)
	var deep: Node3D = TunnelBuilder.build(t, _kit(), func(_at: Vector2) -> float: return FLOOR_Y - 4.0)
	var stilts: Array[Node3D] = _pieces(deep, "Stilt")
	expect_eq(stilts.size(), _pieces(deep, "Rib").size(), "a stilt under every rib over a dip")
	if not stilts.is_empty():
		var col: Node3D = stilts[0].get_node(^"Column") as Node3D
		var foot: Node3D = stilts[0].get_node(^"Foot") as Node3D
		expect_near(stilts[0].position.y + foot.position.y, FLOOR_Y - 4.0, 0.001, "the foot on the ground")
		expect_near(col.scale.y, 4.0 - TunnelBuilder.SLAB_M - TunnelBuilder.FOOT_PROUD_M, 0.001, "the column reaches the foot")
	deep.free()
	var flush: Node3D = TunnelBuilder.build(t, _kit(), func(_at: Vector2) -> float: return FLOOR_Y - 0.4)
	expect_eq(_pieces(flush, "Stilt").size(), 0, "none where the slab sits on the ground")
	flush.free()


func test_the_demo_route_builds() -> void:
	var t: StationProgram.Tunnel = preload("res://src/station_gen/tunnel_demo.gd").demo_tunnel()
	expect_eq(t.shafts().size(), 1, "the demo has a shaft")
	for r: int in range(t.runs().size()):
		var knots: PackedVector2Array = t.run_floor(r, _kit())
		for k: int in range(1, knots.size()):
			var span: float = knots[k].x - knots[k - 1].x
			expect(span <= 0.0 or absf(knots[k].y - knots[k - 1].y) / span <= _kit().max_slope + 0.002,
				"the demo's run %d is within the kit's slope" % r)
	var root: Node3D = TunnelBuilder.build(t, _kit(), func(_at: Vector2) -> float: return 0.0)
	expect_eq(_pieces(root, "Bend").size(), 3, "three bends")
	expect(_pieces(root, "Stilt").size() > 0, "stilts where it rises off the ground")
	root.free()
