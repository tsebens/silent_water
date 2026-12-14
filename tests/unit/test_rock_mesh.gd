extends TestCase
## RockMesh (M36.4, #2412): a formation's carved blocks as a mesh carrying its own surface data.

static var _cache: Array = []


## A straight scarp along x at z = 0, 60 m high over about 20 m, its formation carved, and the cut ground.
func _scarp() -> Array:
	if not _cache.is_empty():
		return _cache
	var g: TerrainGrid = TerrainGrid.create(48, 36, 10.0)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			g.data[g.index(i, j)] = -100.0 - 60.0 * smoothstep(-10.0, 10.0, p.y)
	var rules: RockFormationRules = RockFormationRules.new()
	var found: RockFormations.Result = RockFormations.find(g, [], {}, {}, rules, 5)
	var res: RockCut.Result = RockCut.run(found.formations, g, rules)
	for k: int in found.formations.size():
		found.formations[k].cut = res.profiles[k]
	var field: RockCut.Field = RockCut.Field.make(found.formations)
	var ground: Callable = func(x: float, z: float) -> float: return field.height_at(x, z, g.sample(x, z))
	var plan: RockCarvePlan = RockCarvePlan.build(found.formations[0], g, RockCarveStyle.preset(&"blend"))
	var cs: RockCarve.Cells = RockCarve.cells(plan)
	var u_mid: float = (plan.u_lo + plan.u_hi) * 0.5
	var blocks: Array[RockCarve.Block] = RockCarve.blocks(cs, u_mid - 60.0, u_mid + 60.0)
	_cache = [cs, blocks, ground, RockMesh.build(cs, blocks, ground)]
	return _cache


func test_the_surface_data_stays_in_range() -> void:
	var got: Array = _scarp()
	var a: RockMesh.Arrays = got[3] as RockMesh.Arrays
	var n: int = a.vertex.size()
	expect(a.faces > 1000, "the stretch is meshed: %d faces" % a.faces)
	expect(a.buried > 0, "faces under the seabed are left out: %d" % a.buried)
	expect_eq(a.uv.size(), n, "a bedding UV per vertex")
	expect_eq(a.uv2.size(), n, "a bevel UV per vertex")
	expect_eq(a.color.size(), n, "a colour per vertex")
	expect_eq(a.custom0.size(), n * 4, "four custom floats per vertex")
	var bad: PackedStringArray = PackedStringArray()
	var worn: int = 0
	var crev: int = 0
	var shut: int = 0
	for k: int in n:
		var c: Color = a.color[k]
		var bevel: bool = a.uv2[k] != Vector2.ZERO
		for ch: float in [c.r, c.g, c.b, c.a, a.custom0[k * 4]]:
			if ch < 0.0 or ch > 1.0 or is_nan(ch):
				bad.append("channel %f at %d" % [ch, k])
		if a.uv2[k].y < 0.0 or a.uv2[k].y > 1.0:
			bad.append("across %f at %d" % [a.uv2[k].y, k])
		if a.custom0[k * 4 + 1] < 0.0:
			bad.append("recess %f at %d" % [a.custom0[k * 4 + 1], k])
		if not is_equal_approx(a.normal[k].length(), 1.0):
			bad.append("normal %s at %d" % [a.normal[k], k])
		if c.r > 0.0 and c.r < 0.55:
			bad.append("wear %f at %d" % [c.r, k])
		worn += 1 if c.r >= 0.55 else 0
		crev += 1 if c.g > 0.5 else 0
		shut += 1 if a.custom0[k * 4] > 0.5 else 0
	expect(bad.is_empty(), "values out of range: %s" % ", ".join(bad.slice(0, 5)))
	# Each kind of data is present, but none covers everything.
	for pair: Array in [["worn", worn], ["crevice", crev], ["occluded", shut]]:
		var share: float = float(pair[1] as int) / n
		expect(share > 0.01 and share < 0.7, "%s share %.2f" % [pair[0], share])


func test_wear_lies_on_the_bevels_and_fronts_stay_open() -> void:
	var got: Array = _scarp()
	var a: RockMesh.Arrays = got[3] as RockMesh.Arrays
	var front: int = 0
	var front_crev: int = 0
	for k: int in a.vertex.size():
		var bevel: bool = a.uv2[k] != Vector2.ZERO
		if bevel:
			continue
		expect_eq(a.color[k].r, 0.0, "no wear off the bevels")
		# A face looking straight out from a scarp running along x, above the seabed, on its own cell's face.
		if a.normal[k].z > 0.9 and a.custom0[k * 4 + 2] > 1.0:
			front += 1
			front_crev += 1 if a.color[k].g > 0.5 else 0
	expect(front > 500, "front faces checked: %d" % front)
	expect(float(front_crev) / front < 0.05, "fronts read as open rock: %d of %d in crevice" % [front_crev, front])


func test_bevel_uvs_run_on_unbroken_along_an_edge() -> void:
	var got: Array = _scarp()
	var blocks: Array[RockCarve.Block] = got[1] as Array[RockCarve.Block]
	var checked: int = 0
	var worst: float = 0.0
	var bevel_faces: int = 0
	for b: RockCarve.Block in blocks:
		# Where corners of two bevel faces of one block with the same plane meet (strips, or the fan pieces either side
		# of one edge), both give the corner the same UV.
		var seen: Dictionary = {}
		for f: RockCarve.RockFace in b.faces:
			if not f.bevel:
				continue
			bevel_faces += 1
			expect_eq(f.bevel_uv.size(), f.world.size(), "a bevel UV per corner")
			if f.bevel_uv.size() != f.world.size():
				return
			var plane: Vector3i = Vector3i((f.normal * 1000.0).round())
			for k: int in f.world.size():
				var key: Array = [plane, Vector3i((f.world[k] * 1000.0).round())]
				if seen.has(key):
					var d: Vector2 = (seen[key] as Vector2) - f.bevel_uv[k]
					worst = maxf(worst, maxf(absf(d.x), absf(d.y)))
					checked += 1
				else:
					seen[key] = f.bevel_uv[k]
	expect(bevel_faces > 100, "bevels: %d" % bevel_faces)
	expect(checked > 50, "shared bevel corners: %d" % checked)
	expect(worst < 0.01, "a shared corner's bevel UV agrees on both faces (worst %.4f)" % worst)
	# Along an edge, u runs in metres: two corners' u differs by no more than their distance apart.
	var over: int = 0
	for b: RockCarve.Block in blocks:
		for f: RockCarve.RockFace in b.faces:
			for k: int in f.bevel_uv.size():
				var j: int = (k + 1) % f.bevel_uv.size()
				if absf(f.bevel_uv[j].x - f.bevel_uv[k].x) > f.world[j].distance_to(f.world[k]) * 1.25 + 0.01:
					over += 1
	expect_eq(over, 0, "bevel u is in metres along the edge")


func test_bedding_uvs_are_the_frame() -> void:
	var got: Array = _scarp()
	var cs: RockCarve.Cells = got[0] as RockCarve.Cells
	var blocks: Array[RockCarve.Block] = got[1] as Array[RockCarve.Block]
	var a: RockMesh.Arrays = RockMesh.build(cs, blocks, Callable())
	var k: int = 0
	var off: float = 0.0
	for b: RockCarve.Block in blocks:
		for f: RockCarve.RockFace in b.faces:
			for q: Vector3 in f.frame:
				off = maxf(off, a.uv[k].distance_to(Vector2(q.x, q.y)))
				k += 1
	expect_eq(k, a.vertex.size(), "with no ground, every face is kept")
	expect(off < 1.0e-4, "UV is (u along, y up) of the frame: worst %.5f" % off)


func test_triangles_face_out_and_wind_for_godot() -> void:
	var got: Array = _scarp()
	var a: RockMesh.Arrays = got[3] as RockMesh.Arrays
	var wrong: int = 0
	var tris: int = a.index.size() / 3
	for t: int in tris:
		var i0: int = a.index[t * 3]
		var p0: Vector3 = a.vertex[i0]
		var g: Vector3 = (a.vertex[a.index[t * 3 + 1]] - p0).cross(a.vertex[a.index[t * 3 + 2]] - p0)
		# Godot draws clockwise triangles as front faces: the cross product of the index order points inward.
		if g.length() > 1.0e-6 and g.normalized().dot(a.normal[i0]) > -0.99:
			wrong += 1
	expect_eq(wrong, 0, "every triangle is flat in its face and wound clockwise seen from outside (%d of %d)" % [wrong, tris])
	# Faces look out of the wall: from a scarp whose face looks toward +z, more face area looks out than in.
	var out_area: float = 0.0
	var in_area: float = 0.0
	for t: int in tris:
		var p0: Vector3 = a.vertex[a.index[t * 3]]
		var area: float = (a.vertex[a.index[t * 3 + 1]] - p0).cross(a.vertex[a.index[t * 3 + 2]] - p0).length() * 0.5
		var nz: float = a.normal[a.index[t * 3]].z
		if nz > 0.5:
			out_area += area
		elif nz < -0.5:
			in_area += area
	expect(out_area > 5.0 * in_area, "faces look out of the wall: %.0f m² out, %.0f m² in" % [out_area, in_area])


func test_buried_faces_and_hanging_blocks_go() -> void:
	var got: Array = _scarp()
	var cs: RockCarve.Cells = got[0] as RockCarve.Cells
	var blocks: Array[RockCarve.Block] = got[1] as Array[RockCarve.Block]
	var ground: Callable = got[2] as Callable
	var a: RockMesh.Arrays = got[3] as RockMesh.Arrays
	var deep: int = 0
	for f: int in a.index.size() / 3:
		var lowest: float = INF
		for c: int in 3:
			lowest = minf(lowest, a.custom0[a.index[f * 3 + c] * 4 + 2])
		# A kept triangle's corners can lie under the seabed, but its face is not wholly buried.
		deep += 1 if lowest > 1.0e5 else 0
	expect_eq(deep, 0, "heights over the seabed are real")
	# A copy of a block lifted 30 m clear of everything hangs in the water and goes; a block touching it stays only
	# through it, so it goes too. The rest are kept.
	var lifted: RockCarve.Block = _moved(blocks[blocks.size() / 2], Vector3(0, 80, 0))
	var touching: RockCarve.Block = _moved(lifted, Vector3(0.2, 0.0, 0.0))
	var with: Array[RockCarve.Block] = blocks.duplicate()
	with.append(lifted)
	with.append(touching)
	var kept: Array[RockCarve.Block] = RockMesh.grounded(with, ground)
	expect(not kept.has(lifted) and not kept.has(touching), "blocks hanging in the water go")
	var built: int = 0
	for b: RockCarve.Block in blocks:
		built += 0 if b.faces.is_empty() else 1
	expect_eq(kept.size(), built - a.hanging_blocks, "the carve's own blocks are kept as before")
	# Resting one on the ground holds both.
	var low: float = INF
	for f: RockCarve.RockFace in lifted.faces:
		for w: Vector3 in f.world:
			low = minf(low, w.y - (ground.call(w.x, w.z) as float))
	var rested: RockCarve.Block = _moved(lifted, Vector3(0, -low, 0))
	var chain: RockCarve.Block = _moved(rested, Vector3(0.2, 3.0, 0.0))
	var kept2: Array[RockCarve.Block] = RockMesh.grounded([rested, chain] as Array[RockCarve.Block], ground)
	expect_eq(kept2.size(), 2, "a block resting on the seabed holds one touching it")
	var m: ArrayMesh = a.to_mesh()
	expect(m != null and m.get_surface_count() == 1, "one surface")
	if m != null:
		var fmt: int = m.surface_get_format(0)
		expect((fmt & Mesh.ARRAY_FORMAT_CUSTOM0) != 0, "CUSTOM0 is in the mesh")
		expect_eq((fmt >> Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) & Mesh.ARRAY_FORMAT_CUSTOM_MASK, Mesh.ARRAY_CUSTOM_RGBA_FLOAT,
				"CUSTOM0 is four floats")
		expect((fmt & Mesh.ARRAY_FORMAT_TEX_UV2) != 0, "UV2 is in the mesh")
	expect(RockMesh.build(cs, [] as Array[RockCarve.Block], ground).to_mesh() == null, "no blocks, no mesh")


func test_the_formation_material_reads_the_palette() -> void:
	var m: RockFormationMaterial = RockFormationMaterial.for_role(&"floor_rock")
	expect(m != null and m.shader != null, "a material for a rock role")
	expect(RockFormationMaterial.for_role(&"hull") == null, "none for other roles")
	if m == null:
		return
	var pal: Palette = Palette.main()
	var c: Color = pal.color(&"floor_rock")
	expect_eq(m.get_shader_parameter(&"tint_base") as Vector3, Vector3(c.r, c.g, c.b), "base from the palette")
	var s: Color = pal.color(RockMaterial.SILT)
	expect_eq(m.get_shader_parameter(&"tint_silt") as Vector3, Vector3(s.r, s.g, s.b), "silt from the palette")
	expect_eq(RockFormationMaterial.for_role(&"floor_rock"), m, "shared")


func _moved(b: RockCarve.Block, by: Vector3) -> RockCarve.Block:
	var o: RockCarve.Block = RockCarve.Block.new()
	o.cell = b.cell
	o.u = b.u
	for f: RockCarve.RockFace in b.faces:
		var g: RockCarve.RockFace = RockCarve.RockFace.new()
		g.bevel = f.bevel
		g.normal = f.normal
		g.frame = f.frame
		g.bevel_uv = f.bevel_uv
		for w: Vector3 in f.world:
			g.world.append(w + by)
		o.faces.append(g)
	return o
