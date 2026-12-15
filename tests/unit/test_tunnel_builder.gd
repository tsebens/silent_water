extends TestCase
## Generated stations, step 15 (M32.15, swept M32.18): a routed tunnel built from the tunnel kit's pieces. The run's
## section is swept along the path in real metres: socket to socket on a straight, round each curve, on the program's
## floor, sheared so its walls stay vertical, and stopped either side of a shaft, which has its ladder; ribs stand
## along it, stilts where the ground falls away; and the generated pieces agree with the kit the router plans with.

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
		t.set_geometry(r.vertices, r.radius, r.knots)
	return t


func _pieces(root: Node, prefix: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for n: Node in root.get_children():
		if String(n.name).begins_with(prefix):
			out.append(n as Node3D)
	return out


## The swept run's floor-level corners: every vertex of the run mesh on the floor's surface (section y = 0), as
## world positions.
func _run_mesh(root: Node) -> MeshInstance3D:
	return root.get_node(^"Run") as MeshInstance3D


func _verts(mi: MeshInstance3D) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for i: int in range(mi.mesh.get_surface_count()):
		out.append_array(mi.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	return out


func test_the_pieces_match_the_kit() -> void:
	var text: String = FileAccess.get_file_as_string(COMPONENT)
	var w: RegExMatch = RegEx.create_from_string("\\n\\s+width: ([0-9.]+)").search(text)
	expect(w != null and is_equal_approx(float(w.get_string(1)) / 1000.0, _kit().width_m), "the ribs are the kit's width")
	for piece: String in ["run", "rib", "frame", "collar", "stilt", "shaft_door", "shaft_panel", "shaft_slab"]:
		expect(TunnelBuilder.scene(piece) != null, "the kit has a %s" % piece)
	var run: Node3D = TunnelBuilder.scene("run").instantiate() as Node3D
	var mesh: Mesh = (run.get_node(^"Body").get_child(0) as MeshInstance3D).mesh
	expect_near(mesh.get_aabb().size.z, TunnelBuilder.RUN_PIECE_M, 0.001, "the run piece is %.0f m long" % TunnelBuilder.RUN_PIECE_M)
	expect_near(-mesh.get_aabb().position.y, TunnelBuilder.SLAB_M, 0.001, "its underside a slab below the floor")
	run.free()


func test_a_straight_is_swept_from_collar_to_collar() -> void:
	var t: StationProgram.Tunnel = _tunnel(30.0)
	var root: Node3D = TunnelBuilder.build(t, _kit())
	var path: TunnelPath = t.path()
	expect_eq(_pieces(root, "Collar").size(), 2, "a collar at each socket")
	var run: MeshInstance3D = _run_mesh(root)
	expect(run != null, "the run is swept")
	if run != null:
		var box: AABB = run.mesh.get_aabb()
		expect_near(box.size.x, path.length(), 0.01, "socket to socket, in real metres")
		expect_near(box.size.z, 2.8, 0.01, "the section's width, unscaled")
		expect_eq(run.scale, Vector3.ONE, "the mesh is never scaled: concrete is textured in object space")
		for i: int in range(run.mesh.get_surface_count()):
			expect(run.mesh.surface_get_material(i) != null, "surface %d keeps the piece's material" % i)
	var ribs: Array[Node3D] = _pieces(root, "Rib")
	expect(ribs.size() >= ceili(30.0 / TunnelBuilder.RIB_EVERY_M) - 1, "ribs at most every %.0f m, none in a collar" % TunnelBuilder.RIB_EVERY_M)
	ribs.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.position.x < b.position.x)
	for i: int in range(1, ribs.size()):
		expect(ribs[i].position.distance_to(ribs[i - 1].position) <= TunnelBuilder.RIB_EVERY_M + 0.01, "rib spacing")
	expect(_pieces(root, "Frame").size() > 0, "frames between ribs")
	expect_eq(_pieces(root, "Stilt").size(), 0, "no ground given, no stilts")
	root.free()


func test_a_curve_is_swept_at_the_turn_radius() -> void:
	var t: StationProgram.Tunnel = _tunnel(16.0, 9.0)
	var path: TunnelPath = t.path()
	var arcs: Array[TunnelPath.Piece] = []
	for p: TunnelPath.Piece in path.pieces:
		if p.arc:
			arcs.append(p)
	expect(arcs.size() >= 2, "the offset route curves")
	var root: Node3D = TunnelBuilder.build(t, _kit())
	var verts: PackedVector3Array = _verts(_run_mesh(root))
	# The section's half widths (1.4 m) either side of the centre line: on a curve, every corner of the run mesh
	# stays within that of the arc, measured from the turn's centre.
	for arc: TunnelPath.Piece in arcs:
		var mid: Vector2 = arc.pose(arc.length * 0.5)[0]
		var near: int = 0
		for v: Vector3 in verts:
			var q: Vector2 = Vector2(v.x, v.z)
			if q.distance_to(mid) < 1.5:
				near += 1
				expect(absf(q.distance_to(arc.centre) - _kit().turn_radius_m) <= 1.4 + 0.02,
					"a corner %.2f m off the curve's centre line" % absf(q.distance_to(arc.centre) - _kit().turn_radius_m))
		expect(near > 0, "the run is swept round the curve at %s" % mid)
	root.free()


func test_a_ramp_follows_the_programs_floor_and_stays_vertical() -> void:
	var t: StationProgram.Tunnel = _tunnel(16.0, 9.0, 2.0)
	var path: TunnelPath = t.path()
	expect(path.steepest() > 0.01 and path.steepest() <= _kit().max_slope + 0.002, "a 2 m rise ramps within the kit")
	var root: Node3D = TunnelBuilder.build(t, _kit())
	var run: MeshInstance3D = _run_mesh(root)
	# Every point of the swept floor (section y = 0) sits on the program's floor at its distance along the path.
	var floors: int = 0
	for s: float in path.stations(1.0):
		var pose: Array = path.pose(s)
		var c: Vector2 = pose[0]
		for v: Vector3 in _verts(run):
			if Vector2(v.x, v.z).distance_to(c) < 0.01:
				expect(v.y >= path.floor_at(s) - TunnelBuilder.SLAB_M - 0.01, "nothing below the slab at %.1f m" % s)
				floors += 1
	expect(floors > 0, "the sweep's joints stand on the path")
	for rib: Node3D in _pieces(root, "Rib"):
		expect(is_zero_approx(rib.transform.basis.y.x) and is_zero_approx(rib.transform.basis.y.z), "a rib stands upright")
	root.free()


func test_a_shaft_has_its_ladder_and_breaks_the_sweep() -> void:
	var t: StationProgram.Tunnel = _tunnel(30.0, 0.0, 6.0)
	var path: TunnelPath = t.path()
	expect_eq(path.shafts().size(), 1, "a 6 m rise needs a shaft")
	var root: Node3D = TunnelBuilder.build(t, _kit())
	var shafts: Array[Node3D] = _pieces(root, "Shaft")
	expect_eq(shafts.size(), 1, "the shaft is built")
	if shafts.size() == 1 and path.shafts().size() == 1:
		var sh: Array = path.shafts()[0]
		var rise: float = float(sh[2]) - float(sh[1])
		expect(rise >= _kit().shaft_min_m - 0.01, "no shorter than the kit's shortest shaft: %.2f" % rise)
		var ladder: Ladder = shafts[0].get_node_or_null(^"Ladder") as Ladder
		expect(ladder != null, "with a ladder")
		if ladder != null:
			expect_eq(ladder.rungs, Ladder.rungs_for_rise(rise), "rungs for the rise")
			var climb: PackedVector3Array = ladder.climb_path()
			var top: Vector3 = shafts[0].transform * ladder.transform * climb[climb.size() - 1]
			expect_near(top.y, float(sh[2]), 0.01, "the climb ends on the upper floor")
		expect_eq(_pieces(shafts[0], "ShaftDoor").size(), 2, "a doorway at each floor")
		var spans: Array[Vector2] = TunnelBuilder.swept_spans(path, _kit())
		expect_eq(spans.size(), 2, "the sweep stops either side")
		var at: Vector2 = path.pose(float(sh[0]))[0]
		for v: Vector3 in _verts(_run_mesh(root)):
			expect(Vector2(v.x, v.z).distance_to(at) >= _kit().shaft_length_m * 0.5 - 0.01 or
				Vector2(v.x, v.z).distance_to(at) > 1.45, "no run inside the shaft")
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
	var path: TunnelPath = t.path()
	expect_eq(path.problem, "", "the demo rounds at the kit's radius")
	expect_eq(path.shafts().size(), 1, "the demo has a shaft")
	expect(path.steepest() <= _kit().max_slope + 0.002, "the demo's ramps are within the kit: %.3f" % path.steepest())
	for sh: Array in path.shafts():
		expect(float(sh[2]) - float(sh[1]) >= _kit().shaft_min_m - 0.01, "the demo's shaft is no shorter than the kit's")
	var root: Node3D = TunnelBuilder.build(t, _kit(), func(_at: Vector2) -> float: return 0.0)
	expect(_run_mesh(root) != null, "the run is swept")
	expect(_pieces(root, "Stilt").size() > 0, "stilts where it rises off the ground")
	root.free()


func test_the_run_bakes_its_wear_maps_from_its_section_edges() -> void:
	var root: Node3D = TunnelBuilder.build(_tunnel(16.0, 9.0), _kit())
	var run: MeshInstance3D = _run_mesh(root)
	var baked: int = 0
	var steel: int = 0
	var worn: int = 0
	var occluded: int = 0
	for i: int in range(run.mesh.get_surface_count()):
		var a: Array = run.mesh.surface_get_arrays(i)
		expect(a[Mesh.ARRAY_TEX_UV2] == null and a[Mesh.ARRAY_COLOR] == null, "surface %d carries no mask data" % i)
		var mat: MaterialInstance = run.mesh.surface_get_material(i) as MaterialInstance
		if mat == null or not mat.overrides.has(&"edge_map"):
			continue
		baked += 1
		expect(mat.parent != null, "surface %d's baked material inherits the piece's" % i)
		var edge: Image = (mat.overrides[&"edge_map"] as Texture2D).get_image()
		var ao: Image = (mat.overrides[&"ao_map"] as Texture2D).get_image()
		for x: int in range(edge.get_width()):
			worn += 1 if edge.get_pixel(x, 0).r > 0.5 else 0
			occluded += 1 if ao.get_pixel(x, 0).r < 0.75 else 0
		expect(edge.get_pixel(edge.get_width() - 1, 0).r < 0.01, "the strip ends clear, for the caps")
		var n: Color = (mat.overrides[&"baked_normal"] as Texture2D).get_image().get_pixel(0, 0)
		expect(absf(n.r - 0.5) < 0.01 and n.b > 0.99, "the baked normal is flat")
		if mat.overrides.has(&"tile"):
			steel += 1
			expect(float(mat.overrides[&"tile"]) > 6.0, "the steel's paint keeps its size in metres")
		# Across U the strip fits 0..1; caps read past its end.
		var inside: int = 0
		for uv: Vector2 in a[Mesh.ARRAY_TEX_UV] as PackedVector2Array:
			inside += 1 if uv.x >= 0.0 and uv.x <= 1.0 else 0
		expect(inside > 0, "surface %d's faces sit on its strip" % i)
	expect(baked >= 2, "the concrete and the steel bake their maps: %d" % baked)
	expect(steel >= 1, "the steel tiles its paint by UV")
	expect(worn > 0, "the section's arrises wear")
	expect(occluded > 0, "and its creases occlude")
	# V runs along the tunnel: a straight's far end is its length (times the density) from its start.
	var a0: Array = run.mesh.surface_get_arrays(0)
	var vmax: float = 0.0
	for uv: Vector2 in a0[Mesh.ARRAY_TEX_UV] as PackedVector2Array:
		vmax = maxf(vmax, uv.y)
	expect(vmax > 0.5, "UVs run on along the tunnel, not repeat each joint: %.2f" % vmax)
	root.free()
