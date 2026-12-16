extends TestCase
## Rock that stands apart from the ground behind it (#2462): a carved face that looks back into the hill with open water
## behind it, neither ground nor other rock, is rock standing free of the terrain it was carved from.

## How far out from a face the water behind it is looked for, and how high over the ground that point must stand to count
## as open water (the ground under a back face lies within this of it: its silt hides the joint).
const STEP_M: float = 1.0
const CLEAR_M: float = 2.0
## A face looks back into the hill when its normal points this much against the guide's normal (and out of it when
## along it).
const BACK: float = 0.5
## The most rock with open water behind it, as a share of the face looking out.
const OPEN_SHARE: float = 0.01


## The faces of [param blocks] that look back into the hill with open water behind them: {area (m², every face kept
## above the ground), front (m², of those that look out of the hill), back (m², of those that look into the hill), open (m², of those with open water behind), worst
## (the clearest open point's height over the ground, m), at (that point), at_u and at_v (where its face lies across the guide)}. [param ground] is the cut ground (x, z) -> y.
## Each open face is added to [param spots] as [area, v across the guide, height of the water behind it, u, normal,
## centre]. Blocks the ground does not hold are left out as the mesh leaves them, on [param seat] when given.
static func gaps(cs: RockCarve.Cells, blocks: Array[RockCarve.Block], ground: Callable, spots: Array = [],
		seat: Callable = Callable()) -> Dictionary:
	var fm: RockFormations.Formation = cs.plan.formation
	var kept: Array[RockCarve.Block] = RockMesh.grounded(blocks, seat if seat.is_valid() else ground)
	var rock: Solids = Solids.make(kept)
	var area: float = 0.0
	var front: float = 0.0
	var back: float = 0.0
	var open: float = 0.0
	var worst: float = 0.0
	var at: Vector3 = Vector3.ZERO
	var at_u: float = 0.0
	var at_v: float = 0.0
	for bi: int in kept.size():
		for f: RockCarve.RockFace in kept[bi].faces:
			var n: int = f.world.size()
			if n < 3:
				continue
			var c: Vector3 = Vector3.ZERO
			var fu: float = 0.0
			var ar: float = 0.0
			for k: int in n:
				c += f.world[k] / float(n)
				fu += f.frame[k].x / float(n)
			for k: int in range(1, n - 1):
				ar += (f.world[k] - f.world[0]).cross(f.world[k + 1] - f.world[0]).length() * 0.5
			if c.y < (ground.call(c.x, c.z) as float) - CLEAR_M:
				continue  # under the ground
			area += ar
			var i: int = clampi(roundi(fu / fm.step_m), 0, fm.size() - 1)
			var out: Vector2 = fm.normal[i]
			var facing: float = f.normal.x * out.x + f.normal.z * out.y
			if facing > BACK:
				front += ar
			if -facing < BACK:
				continue
			back += ar
			var q: Vector3 = c + f.normal * STEP_M
			var e: float = q.y - (ground.call(q.x, q.z) as float)
			if e < CLEAR_M or rock.inside(q):
				continue
			open += ar
			spots.append([ar, (Vector2(c.x, c.z) - fm.line[i]).dot(out), e, fu, f.normal, c])
			if e > worst:
				worst = e
				at = q
				at_u = fu
				at_v = (Vector2(c.x, c.z) - fm.line[i]).dot(out)
	return {"area": area, "front": front, "back": back, "open": open, "worst": worst, "at": at, "at_u": at_u, "at_v": at_v}


## The blocks as closed solids, for telling whether a point lies in rock. A block is not one convex solid (the carve
## splits it into strips along a bend), so a point is inside when a vertical ray up from it crosses the block's faces an
## odd number of times.
class Solids:
	extends RefCounted
	var faces: Array = []  # per block: Array[RockCarve.RockFace]
	var boxes: Array[AABB] = []
	var grid: Dictionary = {}  # 4 m (x, z) cell -> PackedInt32Array of blocks

	static func make(blocks: Array[RockCarve.Block]) -> Solids:
		var s: Solids = Solids.new()
		for bi: int in blocks.size():
			var fs: Array[RockCarve.RockFace] = []
			var box: AABB = AABB()
			var first: bool = true
			for f: RockCarve.RockFace in blocks[bi].faces:
				if f.world.size() < 3:
					continue
				fs.append(f)
				for w: Vector3 in f.world:
					box = AABB(w, Vector3.ZERO) if first else box.expand(w)
					first = false
			s.faces.append(fs)
			s.boxes.append(box)
			for gx: int in range(floori(box.position.x / 4.0), floori(box.end.x / 4.0) + 1):
				for gz: int in range(floori(box.position.z / 4.0), floori(box.end.z / 4.0) + 1):
					var key: Vector2i = Vector2i(gx, gz)
					var l: PackedInt32Array = s.grid.get(key, PackedInt32Array()) as PackedInt32Array
					l.append(bi)
					s.grid[key] = l  # (a packed array is a value: store it back)
		return s

	## The heights where the vertical line through (x, z) crosses the faces of the blocks over it, per block.
	func crossings(x: float, z: float) -> Array[PackedFloat32Array]:
		var got: Array[PackedFloat32Array] = []
		var key: Vector2i = Vector2i(floori(x / 4.0), floori(z / 4.0))
		if not grid.has(key):
			return got
		for bi: int in grid[key] as PackedInt32Array:
			var box: AABB = boxes[bi]
			if x < box.position.x or x > box.end.x or z < box.position.z or z > box.end.z:
				continue
			var ys: PackedFloat32Array = PackedFloat32Array()
			for f: RockCarve.RockFace in faces[bi] as Array[RockCarve.RockFace]:
				if absf(f.normal.y) < 1.0e-4 or not _over(f.world, x, z):
					continue
				var w0: Vector3 = f.world[0]
				ys.append(w0.y - (f.normal.x * (x - w0.x) + f.normal.z * (z - w0.z)) / f.normal.y)
			if not ys.is_empty():
				got.append(ys)
		return got

	func inside(q: Vector3) -> bool:
		for ys: PackedFloat32Array in crossings(q.x, q.z):
			var above: int = 0
			for y: float in ys:
				if y > q.y:
					above += 1
			if above % 2 == 1:
				return true
		return false

	## Whether (x, z) lies in the face's outline seen from above (even-odd).
	static func _over(poly: PackedVector3Array, x: float, z: float) -> bool:
		var inside: bool = false
		var m: int = poly.size()
		var j: int = m - 1
		for i: int in m:
			var a: Vector3 = poly[i]
			var b: Vector3 = poly[j]
			if (a.z > z) != (b.z > z) and x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x:
				inside = not inside
			j = i
		return inside


## A generator-like hillside: a drop of [param drop] m at about 45 degrees, winding gently along x.
static func _hill(drop: float) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(56, 48, 10.0)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			var s: float = p.y - 25.0 * sin(p.x / 110.0)
			g.data[g.index(i, j)] = -100.0 - drop * smoothstep(-drop * 0.75, drop * 0.75, s) + 3.0 * sin(p.x / 37.0)
	return g


## The hillside's formations, cut, carved: [formations, ground (x, z) -> y on the cut ground, natural grid].
static func _carved(g: TerrainGrid) -> Array:
	var rules: RockFormationRules = RockFormationRules.new()
	var found: RockFormations.Result = RockFormations.find(g, [], {}, {}, rules, 11)
	var res: RockCut.Result = RockCut.run(found.formations, g, rules)
	for k: int in found.formations.size():
		found.formations[k].cut = res.profiles[k]
	var field: RockCut.Field = RockCut.Field.make(found.formations)
	var ground: Callable = func(x: float, z: float) -> float: return field.height_at(x, z, g.sample(x, z))
	return [found.formations, ground, g]


func _report(fm: RockFormations.Formation, g: TerrainGrid, ground: Callable) -> Dictionary:
	var plan: RockCarvePlan = RockCarvePlan.build(fm, g, RockCarveStyle.preset(&"blend"))
	var cs: RockCarve.Cells = RockCarve.cells(plan)
	return gaps(cs, RockCarve.blocks(cs), ground)


## A box of rock at guide sample [param i] of [param fm], [param v] out from the guide, its bottom at [param y0]:
## [param size] along the guide, out from it and up.
static func _box(fm: RockFormations.Formation, i: int, v: float, y0: float, size: Vector3) -> RockCarve.Block:
	var t: Vector3 = Vector3(fm.tangent[i].x, 0.0, fm.tangent[i].y) * size.x * 0.5
	var n: Vector3 = Vector3(fm.normal[i].x, 0.0, fm.normal[i].y) * size.y * 0.5
	var c: Vector3 = Vector3(fm.line[i].x, y0 + size.z * 0.5, fm.line[i].y) + n.normalized() * v
	var h: Vector3 = Vector3(0.0, size.z * 0.5, 0.0)
	var b: RockCarve.Block = RockCarve.Block.new()
	b.u = i * fm.step_m
	# Each face: its outward axis and the two axes across it.
	for ax: Array in [[n, t, h], [-n, h, t], [t, h, n], [-t, n, h], [h, n, t], [-h, t, n]]:
		var o: Vector3 = ax[0]
		var a: Vector3 = ax[1]
		var e: Vector3 = ax[2]
		var f: RockCarve.RockFace = RockCarve.RockFace.new()
		f.normal = o.normalized()
		for q: Vector3 in [c + o - a - e, c + o + a - e, c + o + a + e, c + o - a + e]:
			f.world.append(q)
			f.frame.append(Vector3(b.u, q.y, 0.0))
		b.faces.append(f)
	return b


func test_the_measure_finds_rock_left_standing_in_open_water() -> void:
	var c: Array = _carved(_hill(60.0))
	var fms: Array[RockFormations.Formation] = c[0]
	expect(not fms.is_empty(), "a face on the hillside")
	if fms.is_empty():
		return
	var fm: RockFormations.Formation = fms[0]
	var ground: Callable = c[1]
	var plan: RockCarvePlan = RockCarvePlan.build(fm, c[2] as TerrainGrid, RockCarveStyle.preset(&"blend"))
	var cs: RockCarve.Cells = RockCarve.cells(plan)
	var i: int = fm.size() / 2
	var at: Callable = func(v: float) -> float:
		var q: Vector2 = fm.line[i] + fm.normal[i] * v
		return ground.call(q.x, q.y) as float
	var size: Vector3 = Vector3(10.0, 10.0, 12.0)
	# On the open floor well out in front of the wall: water all round it.
	var out: Dictionary = gaps(cs, [_box(fm, i, 80.0, at.call(80.0) - 1.0, size)] as Array[RockCarve.Block], ground)
	expect(float(out["open"]) > 50.0, "a block out on the floor has water behind it: %.0f m²" % out["open"])
	# Sunk into the slope with its back deep in the hill: nothing open behind it.
	var sunk: Dictionary = gaps(cs, [_box(fm, i, 0.0, at.call(0.0) - 2.0, Vector3(10.0, 40.0, 12.0))] as Array[RockCarve.Block],
			ground)
	expect(float(sunk["back"]) > 0.0 or float(sunk["area"]) > 0.0, "the sunk block shows")
	expect_eq(float(sunk["open"]), 0.0, "a block sunk into the hill has none")
	# Two blocks, one just behind the other: the front one's back lies against rock.
	var pair: Array[RockCarve.Block] = [_box(fm, i, 80.0, at.call(80.0) - 1.0, size), _box(fm, i, 70.5, at.call(80.0) - 1.0, size)]
	var both: Dictionary = gaps(cs, pair, ground)
	expect(float(both["open"]) < float(out["open"]) * 1.5, "a back against other rock is not open: %.0f m²" % both["open"])


func test_the_rock_meets_the_hill_behind_it() -> void:
	for drop: float in [60.0, 120.0]:
		var c: Array = _carved(_hill(drop))
		var fms: Array[RockFormations.Formation] = c[0]
		expect(not fms.is_empty(), "a face on the %.0f m hillside" % drop)
		for fm: RockFormations.Formation in fms:
			var r: Dictionary = _report(fm, c[2] as TerrainGrid, c[1] as Callable)
			print("  %.0f m hill: fronts %.0f, backs %.0f, open %.0f m², worst %.1f m at u %.0f v %.1f, %s" % [drop, r["front"],
					r["back"], r["open"], r["worst"], r["at_u"], r["at_v"], r["at"]])
			expect(float(r["open"]) < OPEN_SHARE * float(r["front"]), "%.0f m hill: open water behind %.0f m² of rock, %.0f m² of face (worst %.1f m at u %.0f)"
					% [drop, r["open"], r["front"], r["worst"], r["at_u"]])


## Rock with open water under it: the underside faces of [param blocks] whose point 1 m below is neither rock nor
## ground, in m², and the most water under one, m: [area, height].
static func hanging(blocks: Array[RockCarve.Block], ground: Callable) -> Vector2:
	var kept: Array[RockCarve.Block] = RockMesh.grounded(blocks, ground)
	var rock: Solids = Solids.make(kept)
	var area: float = 0.0
	var most: float = 0.0
	for b: RockCarve.Block in kept:
		for f: RockCarve.RockFace in b.faces:
			var n: int = f.world.size()
			if n < 3 or f.normal.y > -0.7:
				continue
			var c: Vector3 = Vector3.ZERO
			for w: Vector3 in f.world:
				c += w / float(n)
			var q: Vector3 = c - Vector3(0.0, STEP_M, 0.0)
			var e: float = q.y - (ground.call(q.x, q.z) as float)
			if e < CLEAR_M or rock.inside(q):
				continue
			for k: int in range(1, n - 1):
				area += (f.world[k] - f.world[0]).cross(f.world[k + 1] - f.world[0]).length() * 0.5
			most = maxf(most, e)
	return Vector2(area, most)


## A face whose top has a gully behind it, then higher ground further back: the face drops 60 m, the gully lies 15 m
## under its top, and the ground 70 m back stands 30 m over it.
static func _gully() -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(56, 48, 10.0)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			var y: float = p.y - 15.0 * sin(p.x / 110.0)
			var h: float = -160.0 + 60.0 * smoothstep(40.0, 5.0, y)  # the face, rising to its top going back (-y)
			h -= 15.0 * smoothstep(5.0, -25.0, y) * smoothstep(-90.0, -45.0, y)  # the gully behind the top
			h += 30.0 * smoothstep(-55.0, -110.0, y)  # the higher ground beyond it
			g.data[g.index(i, j)] = h + 2.0 * sin(p.x / 37.0)
	return g


func test_no_block_bridges_a_gully_behind_the_face() -> void:
	var c: Array = _carved(_gully())
	var fms: Array[RockFormations.Formation] = c[0]
	expect(not fms.is_empty(), "a face in front of the gully")
	var total: float = 0.0
	var most: float = 0.0
	var front: float = 0.0
	for fm: RockFormations.Formation in fms:
		var plan: RockCarvePlan = RockCarvePlan.build(fm, c[2] as TerrainGrid, RockCarveStyle.preset(&"blend"))
		var cs: RockCarve.Cells = RockCarve.cells(plan)
		var blocks: Array[RockCarve.Block] = RockCarve.blocks(cs)
		var h: Vector2 = hanging(blocks, c[1] as Callable)
		total += h.x
		most = maxf(most, h.y)
		front += float(gaps(cs, blocks, c[1] as Callable)["front"])
	print("  gully: %.0f m² of rock over open water (up to %.1f m), %.0f m² of face" % [total, most, front])
	expect(total < OPEN_SHARE * front, "no rock bridges the gully: %.0f m² over open water, up to %.1f m" % [total, most])


## A face rounding over into a brow, the ground behind sagging a little and creeping back up only far behind, the brow
## rising and falling along the face (as behind the game map's chasm wall 28).
static func _plateau() -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(56, 48, 10.0)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			var y: float = p.y - 15.0 * sin(p.x / 110.0)
			var h: float = -160.0 + 60.0 * smoothstep(40.0, -15.0, y)  # the face, rounding over into the brow (-y)
			h -= 2.5 * smoothstep(-15.0, -60.0, y)  # the sag behind the brow
			h += 3.0 * smoothstep(-110.0, -170.0, y)  # creeping back up far behind
			h += 2.5 * sin(p.x / 23.0) * smoothstep(0.0, -30.0, y)  # the brow and the plateau rising and falling along it
			g.data[g.index(i, j)] = h
	return g


func test_a_brow_just_short_of_the_top_holds_the_block() -> void:
	# On the game map's chasm wall 28 the formation's top stands a little over the brow behind it; looking past the brow
	# for ground the block's full height ran thin top blocks 140 m out across the plateau, a beam lying on it (#2462).
	var c: Array = _carved(_plateau())
	var fms: Array[RockFormations.Formation] = c[0]
	expect(not fms.is_empty(), "a face in front of the plateau")
	if fms.is_empty():
		return
	var plan: RockCarvePlan = RockCarvePlan.build(fms[0], c[2] as TerrainGrid, RockCarveStyle.preset(&"blend"))
	var held: int = 0
	var tried: int = 0
	for i: int in range(0, plan.n_l, 10):
		var brow: float = -INF
		var v_brow: float = 0.0
		var v: float = -2.0
		while v > -60.0:
			if plan.nat(plan.us[i], v) > brow:
				brow = plan.nat(plan.us[i], v)
				v_brow = v
			v -= 1.0
		var vh: float = RockCarve._hill_behind(plan, i, 0.0, brow + 1.5)
		tried += 1
		if is_finite(vh) and vh > v_brow - 10.0:
			held += 1
	print("  brow: %d of %d samples hold the block at the brow" % [held, tried])
	expect(tried > 0 and held == tried, "a block 1.5 m over the brow stops at it: %d of %d" % [held, tried])


func test_a_top_falls_behind_what_lies_on_it() -> void:
	# A block's top stays level only under what lies on it: behind that (behind its face, with nothing on it) it falls at
	# the run slope, so a lower block run back past the one on it does not stand out as a long beam (#2462).
	var c: Array = _carved(_hill(60.0))
	var fms: Array[RockFormations.Formation] = c[0]
	var level: float = 0.0
	var falling: float = 0.0
	for fm: RockFormations.Formation in fms:
		var plan: RockCarvePlan = RockCarvePlan.build(fm, c[2] as TerrainGrid, RockCarveStyle.preset(&"blend"))
		var cs: RockCarve.Cells = RockCarve.cells(plan)
		var slope_ny: float = cos(deg_to_rad(plan.style.run_slope_deg))
		for b: RockCarve.Block in RockCarve.blocks(cs):
			var v_fall: float = cs.runs[b.cell].w
			for f: RockCarve.RockFace in b.faces:
				if f.normal.y < 0.9 or f.frame.size() < 3:
					continue
				var v_max: float = -INF
				for x: Vector3 in f.frame:
					v_max = maxf(v_max, x.z)
				var a: float = 0.0
				for k: int in range(1, f.world.size() - 1):
					a += (f.world[k] - f.world[0]).cross(f.world[k + 1] - f.world[0]).length() * 0.5
				if v_max < v_fall - 1.0:  # wholly behind where its top falls
					if f.normal.y > 0.5 * (1.0 + slope_ny):
						level += a
					else:
						falling += a
	print("  tops behind the fall: %.0f m² level, %.0f m² falling" % [level, falling])
	expect(falling > 0.0, "some tops fall behind what lies on them")
	expect(level < 0.01 * (level + falling), "no top stays level behind where it falls: %.0f m²" % level)
