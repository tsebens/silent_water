extends TestCase
## RockCarve (M36.2, #2410): the carve of a formation into blocks, against the prototype (`tools/cliff_spike/cliff4.py`).

const FIXTURE: String = "res://tests/fixtures/rock_carve/golden_wall.json"


## The synthetic wall the golden fixture was made on: a 60 m drop over about 20 m, winding along x, with a ripple.
## (`.asset_work` scripts dumped this grid for the prototype; keep the two in step.)
func _wall_grid() -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(64, 64, 10.0)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			var s: float = p.y - 40.0 * sin(p.x / 90.0)
			g.data[g.index(i, j)] = -100.0 - 60.0 * smoothstep(-10.0, 10.0, s) + 4.0 * sin(p.x / 37.0 + p.y / 23.0)
	return g


func _fixture() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIXTURE)) as Dictionary


## The prototype's guide as a formation.
func _guide(fix: Dictionary, seed_value: int) -> RockFormations.Formation:
	var g: Dictionary = fix["guide"] as Dictionary
	var fm: RockFormations.Formation = RockFormations.Formation.new()
	fm.seed_value = seed_value
	fm.closed = g["closed"] as bool
	fm.step_m = g["step"] as float
	for k: int in (g["line"] as Array).size():
		fm.line.append(Vector2(g["line"][k][0], g["line"][k][1]))
		fm.tangent.append(Vector2(g["tan"][k][0], g["tan"][k][1]))
		fm.normal.append(Vector2(g["nrm"][k][0], g["nrm"][k][1]))
		fm.top.append(g["top"][k] as float)
		fm.foot.append(g["foot"][k] as float)
		fm.foot_v.append(0.0)
	return fm


## The prototype's ground test (look 8 m behind the top), for comparing like with like.
func _style(which: StringName) -> RockCarveStyle:
	var s: RockCarveStyle = RockCarveStyle.preset(which)
	s.look_back = 0.0
	return s


func _carve(fm: RockFormations.Formation, grid: TerrainGrid, style: RockCarveStyle) -> Array:
	var plan: RockCarvePlan = RockCarvePlan.build(fm, grid, style)
	var cs: RockCarve.Cells = RockCarve.cells(plan)
	return [plan, cs, RockCarve.blocks(cs)]


## Stats of one carve, as the fixture keeps them.
func _stats(cs: RockCarve.Cells, blocks: Array[RockCarve.Block]) -> Dictionary:
	var built: int = 0
	var faces: int = 0
	var tris: int = 0
	var bev: int = 0
	for b: RockCarve.Block in blocks:
		built += 1 if not b.faces.is_empty() else 0
		faces += b.faces.size()
		for f: RockCarve.RockFace in b.faces:
			tris += f.world.size() - 2
			bev += 1 if f.bevel else 0
	var d: Array[float] = []
	var ar: Array[float] = []
	for c: RockCarve.Cell in cs.list:
		d.append(c.d)
		ar.append(ConvexSolid.area(c.p))
	d.sort()
	ar.sort()
	return {"cells": cs.list.size(), "cells_built": built, "faces": faces, "tris": tris,
		"bevel_share": float(bev) / maxi(faces, 1), "d_med": d[d.size() / 2], "area_med": ar[ar.size() / 2]}


func _mean(runs: Array, key: String, sub: int = -1) -> float:
	var t: float = 0.0
	for r: Variant in runs:
		var v: Variant = (r as Dictionary)[key]
		t += float((v as Array)[sub]) if sub >= 0 else float(v)
	return t / runs.size()


func _golden(which: StringName) -> void:
	var fix: Dictionary = _fixture()
	var proto: Array = (fix["prototype"] as Dictionary)[String(which)] as Array
	var grid: TerrainGrid = _wall_grid()
	var runs: Array = []
	for sd: int in [3, 1, 2]:
		var out: Array = _carve(_guide(fix, sd), grid, _style(which))
		runs.append(_stats(out[1] as RockCarve.Cells, out[2] as Array[RockCarve.Block]))
	var near: Callable = func(key: String, got: float, want: float, tol: float) -> void:
		expect(absf(got - want) <= tol * want, "%s %s: %.2f against the prototype's %.2f (within %d%%)" % [which, key, got, want, roundi(tol * 100.0)])
	near.call("cells", _mean(runs, "cells"), _mean(proto, "cells"), 0.25)
	near.call("cells built", _mean(runs, "cells_built"), _mean(proto, "cells_built"), 0.25)
	near.call("triangles", _mean(runs, "tris"), _mean(proto, "tris"), 0.25)
	near.call("faces per built cell", _mean(runs, "faces") / _mean(runs, "cells_built"),
			_mean(proto, "faces") / _mean(proto, "cells_built"), 0.25)
	near.call("median cell area", _mean(runs, "area_med"), _mean(proto, "area_pct", 2), 0.3)
	near.call("median set-back", _mean(runs, "d_med"), _mean(proto, "d_pct", 2), 0.5)
	expect(absf(_mean(runs, "bevel_share") - _mean(proto, "bevel_share")) < 0.08,
			"%s bevel share %.2f against %.2f" % [which, _mean(runs, "bevel_share"), _mean(proto, "bevel_share")])


func test_blend_matches_the_prototype_on_its_own_guide() -> void:
	_golden(&"blend")


func test_bedded_matches_the_prototype_on_its_own_guide() -> void:
	_golden(&"bedded")


func test_same_seed_same_blocks_and_any_split_along_u_adds_up() -> void:
	var fix: Dictionary = _fixture()
	var grid: TerrainGrid = _wall_grid()
	var a: Array = _carve(_guide(fix, 5), grid, _style(&"blend"))
	var b: Array = _carve(_guide(fix, 5), grid, _style(&"blend"))
	var ba: Array[RockCarve.Block] = a[2] as Array[RockCarve.Block]
	var bb: Array[RockCarve.Block] = b[2] as Array[RockCarve.Block]
	expect_eq(ba.size(), bb.size(), "same block count")
	var same: bool = ba.size() == bb.size()
	for i: int in mini(ba.size(), bb.size()):
		same = same and ba[i].faces.size() == bb[i].faces.size()
		if same and not ba[i].faces.is_empty():
			same = same and ba[i].faces[0].world == bb[i].faces[0].world
	expect(same, "the same faces, point for point")
	# Blocks built a stretch at a time (as streaming will) are the blocks built all at once.
	var cs: RockCarve.Cells = a[1] as RockCarve.Cells
	var plan: RockCarvePlan = a[0] as RockCarvePlan
	var mid: float = (plan.u_lo + plan.u_hi) * 0.5
	var left: Array[RockCarve.Block] = RockCarve.blocks(cs, -INF, mid)
	var right: Array[RockCarve.Block] = RockCarve.blocks(cs, mid, INF)
	expect_eq(left.size() + right.size(), ba.size(), "the two halves hold every block once")
	var by_cell: Dictionary = {}
	for blk: RockCarve.Block in ba:
		by_cell[blk.cell] = blk
	var agree: bool = true
	for blk: RockCarve.Block in left + right:
		var whole: RockCarve.Block = by_cell.get(blk.cell) as RockCarve.Block
		agree = agree and whole != null and whole.faces.size() == blk.faces.size()
		if agree and not blk.faces.is_empty():
			agree = agree and whole.faces[-1].world == blk.faces[-1].world
	expect(agree, "a block does not depend on which others are built with it")


func test_faces_are_flat_polygons_carried_to_the_world_by_the_frame() -> void:
	var fix: Dictionary = _fixture()
	var out: Array = _carve(_guide(fix, 3), _wall_grid(), _style(&"blend"))
	var plan: RockCarvePlan = out[0] as RockCarvePlan
	var n: int = 0
	var bad_size: int = 0
	var bad_map: int = 0
	var bad_flat: int = 0
	for blk: RockCarve.Block in out[2] as Array[RockCarve.Block]:
		for f: RockCarve.RockFace in blk.faces:
			n += 1
			if f.world.size() < 3 or f.world.size() != f.frame.size():
				bad_size += 1
				continue
			for k: int in f.frame.size():
				var q: Vector3 = f.frame[k]
				if plan.world(q.x, q.y, q.z).distance_to(f.world[k]) > 1.0e-3:
					bad_map += 1
					break
			# Flat in the frame (the bend onto the guide is what may curve it in the world).
			var a: Vector3 = f.frame[0]
			var nn: Vector3 = Vector3.ZERO
			for k: int in range(1, f.frame.size() - 1):
				nn += (f.frame[k] - a).cross(f.frame[k + 1] - a)
			if nn.length() < 1.0e-9:
				continue
			nn = nn.normalized()
			for q: Vector3 in f.frame:
				if absf((q - a).dot(nn)) > 0.02:
					bad_flat += 1
					break
	expect(n > 1000, "a real carve: %d faces" % n)
	expect_eq(bad_size, 0, "every face has three or more points, in both frames")
	expect_eq(bad_map, 0, "every world point is the frame point carried by the plan")
	expect(bad_flat <= n / 200, "faces are flat in the formation's frame: %d of %d bent" % [bad_flat, n])


func test_the_rock_stands_at_the_face_and_runs_back_into_the_hill() -> void:
	var fix: Dictionary = _fixture()
	var out: Array = _carve(_guide(fix, 3), _wall_grid(), _style(&"bedded"))
	var plan: RockCarvePlan = out[0] as RockCarvePlan
	var cs: RockCarve.Cells = out[1] as RockCarve.Cells
	var front: int = 0
	var out_front: int = 0
	var too_deep: int = 0
	for blk: RockCarve.Block in out[2] as Array[RockCarve.Block]:
		var c: RockCarve.Cell = cs.list[blk.cell]
		# The block's own face, set back by the batter and its depth: its back is at most the style's depth behind that,
		# or as far as the hill lies (#2462).
		var own: float = plan.wall(c.m.x) + RockCarve.zfront(plan, c, c.m)
		for f: RockCarve.RockFace in blk.faces:
			for q: Vector3 in f.frame:
				front += 1
				if q.z > plan.wall(q.x) + 3.0:
					out_front += 1
				if q.z < own - maxf(plan.style.deep, RockCarve.HILL_REACH_M + RockCarve.HILL_PAST_M) - 3.0:
					too_deep += 1
	expect(front > 0, "points to check")
	expect_eq(out_front, 0, "no point stands more than 3 m out in front of the wall's foot line")
	expect_eq(too_deep, 0, "no block runs back further than the style's depth or the hill's reach")


func test_a_steep_slope_holds_the_wall_where_the_prototype_test_would_fade_it() -> void:
	# A 60 m drop over about 50 m: the generator's typical face, not the near-upright one the prototype was tuned on.
	var g: TerrainGrid = TerrainGrid.create(48, 40, 10.0)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			g.data[g.index(i, j)] = -100.0 - 60.0 * smoothstep(-25.0, 25.0, p.y)
	var found: RockFormations.Result = RockFormations.find(g, [], {}, {}, RockFormationRules.new(), 11)
	expect_eq(found.formations.size(), 1, "one face: %s" % found.log)
	if found.formations.is_empty():
		return
	var fm: RockFormations.Formation = found.formations[0]
	var held: RockCarvePlan = RockCarvePlan.build(fm, g, RockCarveStyle.preset(&"blend"))
	var proto: RockCarvePlan = RockCarvePlan.build(fm, g, _style(&"blend"))
	var mid: float = (held.u_lo + held.u_hi) * 0.5
	expect(held.w_end(mid) > 0.9, "looking a wall's height back, the slope holds the wall: %.2f" % held.w_end(mid))
	expect(proto.w_end(mid) < 0.25, "looking 8 m back, the rock fades: %.2f" % proto.w_end(mid))


func test_a_split_keeps_the_area_and_a_clip_closes_the_solid() -> void:
	var sq: PackedVector2Array = PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 3), Vector2(0, 3)])
	var parts: Array[PackedVector2Array] = ConvexSolid.split(sq, Vector2(1, 0.3).normalized(), 2.0)
	expect_near(ConvexSolid.area(parts[0]) + ConvexSolid.area(parts[1]), 12.0, 1.0e-4, "the parts add up")
	expect(ConvexSolid.is_convex(ConvexSolid.ccw(parts[0])) and ConvexSolid.is_convex(ConvexSolid.ccw(parts[1])), "both convex")
	# A unit cube, clipped across a corner: seven faces, the cut one a bevel, every edge shared by two faces.
	var faces: Array[ConvexSolid.Face] = []
	for ax: int in 3:
		for sg: float in [-1.0, 1.0]:
			var n: Vector3 = Vector3.ZERO
			n[ax] = sg
			var u: Vector3 = Vector3.ZERO
			u[(ax + 1) % 3] = 1.0
			var v: Vector3 = n.cross(u)
			var c: Vector3 = n * 0.5
			faces.append(ConvexSolid.Face.make(PackedVector3Array([c - u * 0.5 - v * 0.5, c + u * 0.5 - v * 0.5,
					c + u * 0.5 + v * 0.5, c - u * 0.5 + v * 0.5]), n))
	var cut_n: Vector3 = Vector3(1, 1, 1).normalized()
	var cut: Array[ConvexSolid.Face] = ConvexSolid.clip(faces, cut_n, 0.6, true)
	expect_eq(cut.size(), 7, "six faces and the cut")
	var bevels: int = 0
	var edges: Dictionary = {}
	for f: ConvexSolid.Face in cut:
		bevels += 1 if f.bevel else 0
		for k: int in f.pts.size():
			var a: Vector3 = f.pts[k].snapped(Vector3.ONE * 1.0e-4)
			var b: Vector3 = f.pts[(k + 1) % f.pts.size()].snapped(Vector3.ONE * 1.0e-4)
			var key: String = str([a, b]) if str(a) < str(b) else str([b, a])
			edges[key] = int(edges.get(key, 0)) + 1
	expect_eq(bevels, 1, "the cut face is the bevel")
	var open: int = 0
	for key: String in edges:
		open += 0 if int(edges[key]) == 2 else 1
	expect_eq(open, 0, "closed: every edge on two faces")


func test_strips_follow_a_bend_and_keep_the_area() -> void:
	var a: PackedVector3Array = PackedVector3Array([Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(10, 4, 0), Vector3(0, 4, 0)])
	var st: Array[PackedVector3Array] = RockCarve.strips(a, 3.0)
	expect_eq(st.size(), 4, "10 m in strips of at most 3 m")
	var total: float = 0.0
	for s: PackedVector3Array in st:
		var x0: float = INF
		var x1: float = -INF
		var poly: PackedVector2Array = PackedVector2Array()
		for q: Vector3 in s:
			x0 = minf(x0, q.x)
			x1 = maxf(x1, q.x)
			poly.append(Vector2(q.x, q.y))
		expect(x1 - x0 <= 3.0 + 1.0e-4, "strip no wider than 3 m: %.2f" % (x1 - x0))
		total += absf(ConvexSolid.signed_area(poly))
	expect_near(total, 40.0, 1.0e-3, "the strips add up to the face")
	expect_eq(RockCarve.strips(a, 20.0).size(), 1, "a narrow face stays whole")
