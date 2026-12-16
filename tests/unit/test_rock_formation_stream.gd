extends TestCase
## RockFormationStream (M36.5, #2413): the formations built near the focus on the worker pool, with collision, and
## freed out of range.

static var _out: TerrainOutput = null


## A dive output with one formation: a straight scarp along x at z = 0, 60 m high over about 20 m, cut back to its rock.
func _output() -> TerrainOutput:
	if _out != null:
		return _out
	var g: TerrainGrid = TerrainGrid.create(64, 40, 10.0)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			g.data[g.index(i, j)] = -100.0 - 60.0 * smoothstep(-10.0, 10.0, p.y)
	var rules: RockFormationRules = RockFormationRules.new()
	var found: RockFormations.Result = RockFormations.find(g, [], {}, {}, rules, 5)
	var res: RockCut.Result = RockCut.run(found.formations, g, rules)
	for k: int in found.formations.size():
		found.formations[k].cut = res.profiles[k]
	var out: TerrainOutput = TerrainOutput.new()
	out.ok = true
	out.height = res.height
	out.formations = found.formations
	out.uncut_cells = res.uncut_cells
	out.uncut_heights = res.uncut_heights
	_out = out
	return out


func _stream() -> RockFormationStream:
	var s: RockFormationStream = RockFormationStream.new()
	s.radius = 60.0
	s.hysteresis_m = 30.0
	s.collision_range = 40.0
	s.collision_per_frame = 1000
	s.setup(_output())
	return s


func _near(s: RockFormationStream, f: Vector3, r: float) -> int:
	var n: int = 0
	for st: RockFormationStream.Stretch in s.stretches():
		n += 1 if RockFormationStream._distance(st.rect, f) <= r else 0
	return n


func test_the_ground_as_it_was_comes_back_from_the_output() -> void:
	var out: TerrainOutput = _output()
	expect(out.uncut_cells.size() > 20, "the cut lowered cells: %d" % out.uncut_cells.size())
	var nat: TerrainGrid = out.natural_height()
	var raised: int = 0
	for k: int in nat.data.size():
		expect(nat.data[k] >= out.height.data[k], "never below the cut")
		raised += 1 if nat.data[k] > out.height.data[k] + 0.05 else 0
	expect(raised > 20, "the cells come back up: %d" % raised)
	var p: Vector2 = Vector2(0.0, -30.0)
	expect_near(nat.sample(p.x, p.y), -100.0 - 60.0 * smoothstep(-10.0, 10.0, p.y), 0.01, "as the scarp was")


func test_stretches_stream_in_near_the_focus_and_out_away_from_it() -> void:
	var s: RockFormationStream = _stream()
	expect(s.stretches().size() >= 6, "the guide is cut into stretches: %d" % s.stretches().size())
	var f: Vector3 = Vector3(0.0, -150.0, 40.0)
	s.update_focus([f] as Array[Vector3])
	s.finish()
	var want: int = _near(s, f, s.radius)
	expect(want > 0 and want < s.stretches().size(), "some stretches are in range: %d" % want)
	expect_eq(s.built_count(), want, "the stretches in range are built")
	expect_eq(s.pending_count(), 0, "nothing left waiting")
	var meshes: int = 0
	for st: RockFormationStream.Stretch in s.stretches():
		var mi: MeshInstance3D = s.node_of(st)
		if mi != null:
			meshes += 1
			expect(mi.mesh != null and mi.mesh.get_surface_count() == 1, "a built stretch has its mesh")
			expect(mi.material_override is RockFormationMaterial, "on the formation material")
			expect(RockFormationStream._distance(st.rect, f) <= s.radius, "only stretches in range are built")
	expect(meshes > 0, "meshes: %d" % meshes)
	# Just past the radius they stay (hysteresis); far away they go.
	var g: Vector3 = f + Vector3(s.radius * 0.3, 0.0, 0.0)
	s.update_focus([g] as Array[Vector3])
	s.finish()
	expect(s.built_count() >= want - 1, "a short move keeps what is built")
	s.update_focus([Vector3(0.0, -150.0, 2000.0)] as Array[Vector3])
	expect_eq(s.built_count(), 0, "far away everything is freed")
	expect_eq(s.get_child_count(), 0, "no nodes are left")
	s.clear()
	s.free()


func test_a_stretch_is_the_same_whenever_it_is_built() -> void:
	var s: RockFormationStream = _stream()
	var f: Vector3 = Vector3(0.0, -150.0, 40.0)
	s.update_focus([f] as Array[Vector3])
	s.finish()
	var first: Dictionary = _meshes(s)
	s.update_focus([Vector3(0.0, -150.0, 2000.0)] as Array[Vector3])
	expect_eq(s.cells_count(), 1, "the formation's cells are kept for a while")
	s.keep_cells = 0
	s.update_focus([Vector3(0.0, -150.0, 2000.0)] as Array[Vector3])
	expect_eq(s.cells_count(), 0, "past the keep, the cells go")
	s.update_focus([f] as Array[Vector3])
	s.finish()
	var again: Dictionary = _meshes(s)
	expect_eq(again.keys().size(), first.keys().size(), "the same stretches")
	for k: Variant in first:
		expect(again.has(k) and (again[k] as PackedVector3Array) == (first[k] as PackedVector3Array),
				"stretch %s is built the same" % str(k))
	s.clear()
	s.free()


func test_near_stretches_collide() -> void:
	var s: RockFormationStream = _stream()
	var f: Vector3 = Vector3(0.0, -150.0, 40.0)
	s.update_focus([f] as Array[Vector3])
	s.finish()
	s.update_focus([f] as Array[Vector3])
	var want: int = 0
	for st: RockFormationStream.Stretch in s.stretches():
		if s.node_of(st) != null and RockFormationStream._distance(st.rect, f) <= s.collision_range:
			want += 1
	expect(want > 0, "stretches within collision range: %d" % want)
	expect_eq(s.collision_count(), want, "those, and only those, have a body")
	for st: RockFormationStream.Stretch in s.stretches():
		if st.body == null:
			continue
		expect_eq(st.body.collision_layer, TerrainTile.LAYER_EXTERIOR, "on the exterior layer")
		var shape: ConcavePolygonShape3D = (st.body.get_child(0) as CollisionShape3D).shape as ConcavePolygonShape3D
		var mesh: ArrayMesh = s.node_of(st).mesh as ArrayMesh
		var arrays: Array = mesh.surface_get_arrays(0)
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var vtx: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var faces: PackedVector3Array = shape.get_faces()
		expect_eq(faces.size(), idx.size(), "the shape is the mesh's triangles")
		var off: float = 0.0
		for k: int in mini(idx.size(), faces.size()):
			off = maxf(off, faces[k].distance_to(vtx[idx[k]]))
		expect(off < 1.0e-4, "corner for corner (worst %.5f)" % off)
		expect(st.body.get_parent() == s.node_of(st), "in the stretch's own frame")
	# Building follows the first focus point (the sub); collision comes to built stretches near any of them.
	var aside: Vector3 = f + Vector3(s.radius * 0.8, 0.0, 0.0)
	s.update_focus([aside] as Array[Vector3])
	var only_aside: int = s.collision_count()
	s.update_focus([aside, f] as Array[Vector3])
	expect(s.collision_count() > only_aside, "a second focus point gives its stretches collision too: %d against %d" % [s.collision_count(), only_aside])
	s.collision_range = 0.0
	s.update_focus([f] as Array[Vector3])
	expect_eq(s.collision_count(), 0, "no range, no bodies")
	s.clear()
	s.free()


func test_collision_comes_one_stretch_a_frame_nearest_first() -> void:
	var s: RockFormationStream = _stream()
	s.collision_per_frame = 1
	var f: Vector3 = Vector3(0.0, -150.0, 40.0)
	s.collision_range = 0.0
	s.update_focus([f] as Array[Vector3])
	s.finish()
	s.collision_range = 1000.0
	var built: int = s.built_count()
	expect(built > 1, "more than one stretch to collide: %d" % built)
	s.update_focus([f] as Array[Vector3])
	expect_eq(s.collision_count(), 1, "one shape a frame")
	var first: RockFormationStream.Stretch = null
	var best: float = INF
	for st: RockFormationStream.Stretch in s.stretches():
		if s.node_of(st) != null and RockFormationStream._distance(st.rect, f) < best:
			best = RockFormationStream._distance(st.rect, f)
			first = st
	expect(first != null and first.body != null, "the nearest first")
	for k: int in built:
		s.update_focus([f] as Array[Vector3])
	var with_mesh: int = 0
	for st: RockFormationStream.Stretch in s.stretches():
		with_mesh += 1 if s.node_of(st) != null and not st.faces.is_empty() else 0
	expect_eq(s.collision_count(), with_mesh, "and in time all of them")
	s.clear()
	s.free()


func test_fallen_rock_comes_and_goes_with_its_stretch() -> void:
	var s: RockFormationStream = _stream()
	var f: Vector3 = Vector3(0.0, -150.0, 40.0)
	s.update_focus([f] as Array[Vector3])
	s.finish()
	s.update_focus([f] as Array[Vector3])
	var rocks: int = 0
	var hulls: int = 0
	var with_rock: RockFormationStream.Stretch = null
	for st: RockFormationStream.Stretch in s.stretches():
		if s.node_of(st) == null:
			continue
		rocks += st.rock_xf.size()
		for b: MultiMeshInstance3D in st.rock_batches:
			expect(b.get_parent() == s.node_of(st), "batches hang under the stretch's node")
		if st.body != null:
			for c: Node in st.body.get_children():
				hulls += 1 if (c as CollisionShape3D).shape is ConvexPolygonShape3D else 0
		if with_rock == null and not st.rock_xf.is_empty():
			with_rock = st
	expect(rocks > 50, "rock lies at the foot: %d" % rocks)
	expect(hulls > 0, "the boulders near the focus collide: %d" % hulls)
	var drawn: int = 0
	if with_rock != null:
		for b: MultiMeshInstance3D in with_rock.rock_batches:
			drawn += b.multimesh.instance_count
		expect(drawn >= with_rock.rock_xf.size(), "every rock drawn: %d for %d" % [drawn, with_rock.rock_xf.size()])
	s.update_focus([f + Vector3(0.0, 0.0, 5000.0)] as Array[Vector3])
	var left: int = 0
	for st: RockFormationStream.Stretch in s.stretches():
		left += st.rock_xf.size() + st.rock_batches.size()
	expect_eq(left, 0, "out of range, the rock goes with the stretch")
	s.clear()
	s.rockfall = false
	s.setup(_output())
	s.update_focus([f] as Array[Vector3])
	s.finish()
	rocks = 0
	for st: RockFormationStream.Stretch in s.stretches():
		rocks += st.rock_xf.size()
	expect(s.built_count() > 0 and rocks == 0, "rockfall off: the rock alone")
	s.clear()
	s.free()


func test_the_site_streams_its_formations() -> void:
	var site: TerrainSite = TerrainSite.new()
	site.fog_distance = 100.0
	site.collision_range = 40.0
	site.decoration_radius = 0.0
	site.build(_output())
	expect(site.formations != null, "the site has a formation stream")
	if site.formations == null:
		site.free()
		return
	site.formations.radius = 60.0
	var f: Vector3 = Vector3(0.0, -150.0, 40.0)
	site.update_focus(f, [f] as Array[Vector3])
	site.formations.finish()
	expect(site.formations.built_count() > 0, "built near the sub: %d" % site.formations.built_count())
	site.show_formations = false
	site.update_focus(f, [f] as Array[Vector3])
	expect_eq(site.formations.built_count(), 0, "turned off, they go")
	site.clear()
	expect(site.formations == null, "clear frees the stream")
	site.free()


func _meshes(s: RockFormationStream) -> Dictionary:
	var d: Dictionary = {}
	for st: RockFormationStream.Stretch in s.stretches():
		var mi: MeshInstance3D = s.node_of(st)
		if mi != null:
			d[st.index] = (mi.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	return d


func test_the_drape_box_view_draws_each_piece_as_a_coloured_box() -> void:
	# Spike #2484: with the rules' drape_boxes on, the stretches carry the pieces' boxes, not carved rock.
	var rules: RockFormationRules = RockFormationRules.new()
	rules.drape_boxes = true
	var st: RockCarveStyle = rules.carve_style()
	expect(st.drape and st.boxes, "the rules turn on the drape and the box view")
	expect(not RockFormationRules.new().carve_style().boxes, "off by default")
	var s: RockFormationStream = RockFormationStream.new()
	s.radius = 60.0
	s.rockfall = false
	s.setup(_output(), st)
	var f: Vector3 = Vector3(0.0, -150.0, 40.0)
	s.update_focus([f] as Array[Vector3])
	s.finish()
	var meshes: int = 0
	var swatches: Array[Color] = []
	for sw: StringName in RockBoxes.SWATCHES:
		swatches.append(Palette.main().color(sw))
	for stx: RockFormationStream.Stretch in s.stretches():
		var mi: MeshInstance3D = s.node_of(stx)
		if mi == null or mi.mesh == null:
			continue
		meshes += 1
		expect(not (mi.material_override is RockFormationMaterial), "on the box material")
		var cols: PackedColorArray = (mi.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		for c: Color in cols:
			var one: bool = false
			for sw: Color in swatches:  # a swatch, shaded by its face's slope
				var k: float = (c.r + c.g + c.b) / (sw.r + sw.g + sw.b)
				one = one or (k > 0.5 and k < 1.01 and absf(c.r - sw.r * k) < 0.01 and absf(c.g - sw.g * k) < 0.01
						and absf(c.b - sw.b * k) < 0.01)
			expect(one, "every box is one of the three swatches: %s" % c)
			if not one:
				break
	expect(meshes > 0, "boxes are built: %d" % meshes)
	s.clear()
	s.free()

