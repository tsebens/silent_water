class_name RockPlates
extends RefCounted
## The cap plates on the draped route (spike #2484): a stack of a few large, thin plates on the box's flat top, built in
## the carve's own frame and carried to the world by the same map as the face ([method RockCarve._to_world]), so they
## drape with it behind the brow and bend with the guide. Laid out as the rim cap's plates were ([RockRim], #2470): the
## lowest level just behind the face's top edge, each level above set further back, reaching further back and a bed higher, the
## joints staggered from level to level, cracks across. No ground is asked: a plate lies only where the face has rock
## (the carve's share of at least 0.8, so not down a tapering end) and reaches back no further than the box does.

## w is measured back from the face's real top edge ([member RockCarvePlan.edge_v]), not the brow: the top cells stand
## set back from it, and plates measured from the brow overhung the face.
## The plates' size, as a share of the wall's median height (the rules' rim share), and one bed's height.
const SHARE: float = 0.5
const BED_M: float = 4.2
## Plates of less area are left out; their outlines get a point every this many metres, so they follow a bend.
const MIN_AREA_M2: float = 27.0
const DENSE_M: float = 6.0
## A plate's sides run this far under the box's top.
const SEAT_M: float = 1.5


## One plate: its outline in (u along the guide, w back from the face's top edge), counter-clockwise, its top (above the base, in
## the carve's frame), its level and a bevel.
class Plate:
	extends RefCounted
	var uw: PackedVector2Array = PackedVector2Array()
	var top: float = 0.0
	var level: int = 0
	var u: float = 0.0
	var bev: float = 0.0
	var id: int = 0


## The plates over a draped formation's box (none where the wall is too low for a cap).
static func layout(cs: RockCarve.Cells) -> Array[Plate]:
	var out: Array[Plate] = []
	var plan: RockCarvePlan = cs.plan
	var n: int = plan.n_l
	var drop_med: float = RockRim._median(plan.drop_u)
	if n < 4 or drop_med < RockRim.MIN_DROP_M or plan.edge_v.is_empty():
		return out
	var rim_w: float = SHARE * drop_med
	var rr: RandomNumberGenerator = RandomNumberGenerator.new()
	rr.seed = hash([plan.seed_value, 77, &"plates"])
	# How far back a plate may reach: to the box's back, and not where the face has faded.
	var wcap: PackedFloat32Array = PackedFloat32Array()
	wcap.resize(n)
	var wmax: float = 0.0
	for i: int in n:
		var ok: bool = plan.w_end(plan.us[i]) >= 0.8  # not down a tapering end
		wcap[i] = minf(maxf(1.7 * rim_w, 12.0), maxf(plan.edge_v[i] - plan.back_v[i], 0.0)) if ok else 0.0
		wmax = maxf(wmax, wcap[i])
	var plates: Array[RockCarve.Cell] = []
	var level_of: PackedInt32Array = PackedInt32Array()
	for k: int in RockRim.PLATE_LEVELS:
		var u: float = plan.u_lo - rr.randf_range(0.2, 0.8) * RockRim.PLATE_LONG * rim_w
		while u < plan.u_hi:
			var long: float = rr.randf_range(0.7, 1.3) * RockRim.PLATE_LONG * rim_w
			if k == 0 or rr.randf() < RockRim.PLATE_KEEP:
				var w0: float = 1.2 + k * rr.randf_range(0.6, 1.0) * RockRim.PLATE_STEP * rim_w
				var w1: float = w0 + rr.randf_range(0.8, 1.2) * RockRim.PLATE_DEEP * rim_w
				var c: RockCarve.Cell = RockCarve.Cell.make(RockRim._plate(rr, u, u + long, w0, w1),
						rr.randf_range(0.0, 0.5), 0.0)
				c.tag = plates.size()
				plates.append(c)
				level_of.append(k)
			u += long + rr.randf_range(-0.12, 0.05) * rim_w
	if plates.is_empty():
		return out
	var work: RockCarve._Work = RockCarve._Work.new()
	work.setup(plan, plates)
	work.widest = 0.0
	for c: RockCarve.Cell in plates:
		var bx: Vector4 = ConvexSolid.box(c.p)
		work.widest = maxf(work.widest, bx.y - bx.x)
	for _k: int in plates.size():
		if rr.randf() < 0.5:
			var u0: float = rr.randf_range(plan.u_lo, plan.u_hi)
			var w0: float = rr.randf_range(1.2, maxf(wmax * 0.7, 1.3))
			work.wander(rr, 1, w0, w0 + rr.randf_range(0.5, 1.6) * rim_w, u0, rr.randfn(0.0, 0.25), 0.2,
					Vector2(12.0, 30.0), u0 - 24.0, u0 + 24.0, Callable(), rr, RockRim.CRACK_JIT_M, RockRim.CRACK_BEV_M)
		else:
			var u0: float = rr.randf_range(plan.u_lo, plan.u_hi)
			var w0: float = rr.randf_range(1.2, maxf(wmax * 0.8, 1.3))
			work.wander(rr, 0, u0, u0 + rr.randf_range(0.5, 1.8) * rim_w, w0, rr.randfn(0.0, 0.08), 0.1,
					Vector2(15.0, 36.0), w0 - 18.0, w0 + 18.0, Callable(), rr, RockRim.CRACK_JIT_M, RockRim.CRACK_BEV_M)
	var cells: Array[RockCarve.Cell] = work.all()
	var ci: int = 0
	while ci < cells.size():
		var c: RockCarve.Cell = cells[ci]
		ci += 1
		var q0: PackedVector2Array = ConvexSolid.ccw(c.p)
		var bx0: Vector4 = ConvexSolid.box(q0)
		# No plate across two pieces of the face (#2484): split at the boundary and try each part.
		var cross: float = NAN
		for ub: float in plan.seg_lo:
			if ub > bx0.x + 0.5 and ub < bx0.y - 0.5:
				cross = ub
				break
		if not is_nan(cross):
			for part: PackedVector2Array in ConvexSolid.split(q0, Vector2(1.0, 0.0), cross):
				if part.size() >= 3:
					var h: RockCarve.Cell = RockCarve.Cell.make(part, c.d, c.bev)
					h.tag = c.tag
					cells.append(h)
			continue
		var cw: float = INF
		var us: float = bx0.x
		while us <= bx0.y + 0.01:
			cw = minf(cw, plan.ip(clampf(us, plan.u_lo, plan.u_hi), wcap))
			us += 3.0
		q0 = ConvexSolid.split(q0, Vector2(0.0, 1.0), cw)[0]
		var ar: float = ConvexSolid.area(q0) if q0.size() >= 3 else 0.0
		if ar < MIN_AREA_M2:
			# A long plate the reach cuts down somewhere along it is halved and tried again.
			if ar < 0.5 * ConvexSolid.area(c.p) and bx0.y - bx0.x >= 0.4 * rim_w:
				for part: PackedVector2Array in ConvexSolid.split(c.p, Vector2(1.0, 0.0), 0.5 * (bx0.x + bx0.y)):
					if part.size() >= 3:
						var h: RockCarve.Cell = RockCarve.Cell.make(part, c.d, c.bev)
						h.tag = c.tag
						cells.append(h)
			continue
		var q: PackedVector2Array = PackedVector2Array()
		for a: int in q0.size():
			var b: Vector2 = q0[(a + 1) % q0.size()]
			var ne: int = maxi(1, int(q0[a].distance_to(b) / DENSE_M))
			for t: int in ne:
				var x: Vector2 = q0[a].lerp(b, float(t) / ne)
				q.append(Vector2(x.x, maxf(x.y, 0.9)))
		var pl: Plate = Plate.new()
		pl.uw = q
		pl.u = ConvexSolid.centroid(q0).x
		pl.level = level_of[c.tag]
		var sid: int = plan.seg_at(pl.u)
		var t0: float = plan.top_line(sid, pl.u) if sid >= 0 else plan.ip(pl.u, plan.top_slab)
		pl.top = t0 + RockRim.RIM_OVER_M + pl.level * BED_M - c.d
		if sid >= 0 and not plan.step_share.is_empty():  # back from a step's receding end, as the cells under it are
			for side: int in [-1, 1]:
				var nb: int = sid + side
				if nb < 0 or nb >= plan.seg_lo.size():
					continue
				var b: int = sid if side < 0 else nb
				var ub: float = plan.seg_lo[b]
				var t_nb: float = plan.seg_top[nb].x + plan.seg_top[nb].y * (ub - plan.seg_lo[nb])
				var h: float = pl.top + plan.base_line(sid, ub) - t_nb
				if h > 0.0:
					var lim: float = ub - side * plan.step_share[b] * h * 1.3
					q = ConvexSolid.split(q, Vector2(float(side), 0.0), side * lim)[0] if q.size() >= 3 else q
				# And as the top bed's side recedes going back ([method RockCarve.step_side]); w is about the depth.
				var ss: Vector4 = RockCarve.step_side(plan, sid, side, plan.top_line(sid, pl.u) - 1.0)
				if ss.w > 0.5 and q.size() >= 3:
					q = ConvexSolid.split(q, Vector2(float(side), ss.y), side * (ss.x - side * 1.0) + ss.y * ss.z)[0]
			if q.size() < 3 or ConvexSolid.area(q) < MIN_AREA_M2:
				continue
			q = ConvexSolid.ccw(q)
			pl.u = ConvexSolid.centroid(q).x
		pl.uw = q
		pl.bev = c.bev
		pl.id = out.size()
		out.append(pl)
	return out


## A plate as a block of the carve: its top, a bevelled rim, and sides down under the box's top, in the carve's frame.
static func block(plan: RockCarvePlan, pl: Plate) -> RockCarve.Block:
	var st: RockCarveStyle = plan.style
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = hash([plan.seed_value, &"plate", pl.id])
	var q: PackedVector2Array = pl.uw
	var n: int = q.size()
	if n < 3:
		return null
	var cen: Vector2 = ConvexSolid.centroid(q)
	var r_mean: float = 0.0
	for x: Vector2 in q:
		r_mean += x.distance_to(cen) / n
	var bw: float = minf(maxf(pl.bev, r.randf_range(st.bevel.x, st.bevel.y)) * RockRim.BEVEL_SCALE, 0.08 * r_mean)
	var m: Vector2 = Vector2(pl.u, pl.top)
	var sid: int = plan.seg_at(pl.u)  # its piece's own base (#2484)
	# A point (u, y above the base, w back from the face's top edge) in the plate's block frame (about m, the face at z0 = 0).
	var loc: Callable = func(u: float, y: float, w: float) -> Vector3:
		return Vector3(u - m.x, y - m.y, plan.ip(u, plan.edge_v) - w - plan.wall(u))
	var top_pts: PackedVector2Array = PackedVector2Array()
	for x: Vector2 in q:
		top_pts.append(x + (cen - x).normalized() * bw)
	var tp: PackedVector3Array = PackedVector3Array()
	var md: PackedVector3Array = PackedVector3Array()
	var lo: PackedVector3Array = PackedVector3Array()
	for k: int in n:
		tp.append(loc.call(top_pts[k].x, pl.top, top_pts[k].y) as Vector3)
		md.append(loc.call(q[k].x, pl.top - bw, q[k].y) as Vector3)
		var tk: float = plan.top_line(sid, q[k].x) if sid >= 0 else plan.ip(q[k].x, plan.top_slab)
		var seat: float = minf(pl.top - bw - 0.5, tk - SEAT_M)
		lo.append(loc.call(q[k].x, seat, q[k].y) as Vector3)
	var blk: RockCarve.Block = RockCarve.Block.new()
	blk.cell = -1 - pl.id
	blk.u = pl.u
	var faces: Array = []  # [points, outward normal in the frame, bevel]
	faces.append([tp, Vector3(0.0, 1.0, 0.0), false])
	var bot: PackedVector3Array = lo.duplicate()
	bot.reverse()
	faces.append([bot, Vector3(0.0, -1.0, 0.0), false])
	for a: int in n:
		var b: int = (a + 1) % n
		var e: Vector2 = q[b] - q[a]
		var o: Vector2 = Vector2(e.y, -e.x).normalized()  # outward in (u, w)
		var out_n: Vector3 = Vector3(o.x, 0.0, -o.y)  # w runs against z
		faces.append([PackedVector3Array([tp[a], md[a], md[b], tp[b]]), (out_n + Vector3.UP).normalized(), true])
		faces.append([PackedVector3Array([md[a], lo[a], lo[b], md[b]]), out_n, false])
	var along: float = 0.0
	for fc: Array in faces:
		var pts: PackedVector3Array = fc[0] as PackedVector3Array
		var nrm: Vector3 = fc[1] as Vector3
		var bev: bool = fc[2] as bool
		var l: float = pts[0].distance_to(pts[3]) if bev else 0.0
		for strip: PackedVector3Array in RockCarve.strips(pts, DENSE_M):
			var rf: RockCarve.RockFace = RockCarve.RockFace.new()
			rf.bevel = bev
			for x: Vector3 in strip:
				rf.frame.append(RockCarve._to_frame(plan, x, m, 0.0))
				rf.world.append(RockCarve._to_world(plan, x, m, 0.0, sid))
				if bev:  # along the edge in metres, across from the top (0) to the side (1)
					var t: float = clampf((pts[0].y - x.y) / maxf(bw, 1.0e-6), 0.0, 1.0)
					var d: Vector3 = (pts[3] - pts[0]).normalized()
					rf.bevel_uv.append(Vector2(along + (x - pts[0]).dot(d), t))
			RockCarve._orient(plan, rf, strip, nrm, m, 0.0, sid)
			blk.faces.append(rf)
		along += l
	return blk
