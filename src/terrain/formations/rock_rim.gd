class_name RockRim
extends RefCounted
## The rim cap of a chasm wall (M36.7, #2415), and of every cliff with the rules' rim_cliffs (#2470): behind the top
## of the wall the same rock runs back as a cap of a few very large plates, seen from above. They stack like the bedded
## tops of the Aran cliffs: the lowest lies on the face's top, each one above is set back further from the face, reaches
## further back and stands a bed higher, and along the wall the joints between plates are staggered from one level to
## the next; the stack dips gently. Edges are bevelled, corners chipped, cracks cross the plates. It stands a little
## proud at the rim and goes under the silt further back. First ported from the prototype's `RIM`
## (`tools/cliff_spike/cliff4.py`, #2302), which tiled the cap in rows.
##
## The layout is made at the cut stage, from the formation's cut profile and the ground as it was, because the seabed
## cut needs it: the silt is cleared down to the tops of the slabs near the rim and banks back up round them
## ([method Cap.limit]). The stream meshes the slabs with the rest of a stretch ([method mesh]).
##
## Lengths are those of the prototype's approved chasm (built at a third of its size, `SCALE=3`), so three times its
## units. Slabs are left out where they would be squeezed behind a bend of the wall, sheared into an arc, folded over a
## sharp bend, past where the ground falls away behind (a ridge), nearer another stretch of the wall, or sunk in a pit.

## The cap's silt grid across the rim, metres per row.
const ROW_M: float = 1.5
## How far a slab's silt limit lets the silt stand over it further back, at most.
const CLEAR_M: float = 9.0
## How steeply the silt banks back up behind a capped rim, and round the cleared slabs (metres up per metre).
const BANK: float = 0.8
const BANK_MAX: float = 2.5
const BANK_REACH_M: float = 15.0
## Behind the top's front the bank fades to the ground as it was, from this far back over the next.
const BANK_KEEP_M: float = 24.0
const BANK_KEEP_OVER_M: float = 30.0
## A slab stands no further than this clear of the lowest ground round it; its sides run this far down.
const STAND_M: float = 10.5
const SIDE_M: float = 21.0
## The lowest plate's top: how far over the face's top.
const RIM_OVER_M: float = 0.9
## The plates (#2470), in slab sizes (the rules' share of the wall's height): how many levels the stack has at most,
## how long a plate is along the wall, how deep back, how much further back each level's front is set, and the share
## of plates kept above the lowest level (the rest leave gaps where the one below shows).
const PLATE_LEVELS: int = 3
const PLATE_LONG: float = 1.6
const PLATE_DEEP: float = 1.1
const PLATE_STEP: float = 0.25
const PLATE_KEEP: float = 0.7
## The stack's gentle dip, height per metre (a deviation).
const DIP: float = 0.025
## Slabs of less area are left out; long edges get a point every this many metres, so a slab follows a bend.
const MIN_AREA_M2: float = 27.0
const DENSE_M: float = 6.0
## Behind a sharp outward bend the cap fans out: no slab lies more than this many times its own area on the ground.
const STRETCH: float = 1.8
## No slab smaller than this share of a slab is a blade: a sliver a crack cut off lies flush with its slab.
const SLIVER: float = 0.1
## The slab's top and its bevel, chips and cracks, as multiples of the face's (the style's bevel and chip sizes).
const BEVEL_SCALE: float = 6.0
const CHIP_SCALE: float = 4.5
const CRACK_JIT_M: float = 1.05
const CRACK_BEV_M: float = 0.36
## A slab shows (its silt is cleared) when it lifts at least this far over the silt.
const SHOW_LIFT_M: float = -0.9
## A wall less tall than this (median) gets no cap.
const MIN_DROP_M: float = 12.0
## Where the macro grid ends: no slab within this of the map's edge.
const EDGE_M: float = 12.0


## One slab: its outline in (u along the guide, w back from the cap's front), counter-clockwise, and its top.
class Slab:
	extends RefCounted
	var uw: PackedVector2Array = PackedVector2Array()
	var top: float = 0.0
	## The silt is cleared down to its top.
	var shows: bool = false
	## u of its middle, for streaming.
	var u: float = 0.0
	## The bevel the crack cuts asked for (at least).
	var bev: float = 0.0
	## Index among the slabs, for its own random draws.
	var id: int = 0


## A formation's cap. Per sample of the cut profile: where the cap's front lies (v) and how steeply the silt banks.
class Cap:
	extends RefCounted
	var seed_value: int = 0
	## The slabs' size (a share of the wall's median height).
	var rim_w: float = 0.0
	var front: PackedFloat32Array = PackedFloat32Array()
	var bank: PackedFloat32Array = PackedFloat32Array()
	## The silt limit fades out over this far back.
	var w_clear: float = 0.0
	## One gentle dip of every bed: height per metre in x and z.
	var dip: Vector2 = Vector2.ZERO
	var slabs: Array[Slab] = []
	## How far back the cap reaches, and its silt limit: n rows of [member nw] (each [constant ROW_M] further back),
	## world heights (INF where none). Made by [method build_grid].
	var back: float = 0.0
	var nw: int = 0
	var grid: PackedFloat32Array = PackedFloat32Array()

	## The silt at sample i (a towards the next) and v, `y` the ground the cut leaves there: no higher than the slab
	## tops near the rim.
	func limit(i: int, a: float, v: float, y: float) -> float:
		var n: int = front.size()
		var i1: int = mini(i + 1, n - 1)
		var w: float = lerpf(front[i], front[i1], a) - v
		var k: int = roundi(w / ROW_M)
		if k < 0 or k >= nw:
			return y
		var iu: int = i1 if a >= 0.5 else i
		var h: float = grid[iu * nw + k]
		if h >= y:
			return y
		return minf(y, maxf(h, y - CLEAR_M * (0.4 + 0.6 * clampf(1.0 - w / w_clear, 0.0, 1.0))))

	## The silt limit from the slabs that show: each clears its own cells to just under its top, and round them the
	## silt climbs back at [constant BANK] (two sweeps of a chamfer distance; four round a ring, which wraps).
	func build_grid(p: RockCut.Profile) -> void:
		var n: int = p.size()
		nw = int(back / ROW_M) + 2
		grid.resize(n * nw)
		grid.fill(INF)
		for s: Slab in slabs:
			if not s.shows:
				continue
			var b: Vector4 = ConvexSolid.box(s.uw)
			var i0: int = floori(b.x / p.step_m)
			var i1: int = ceili(b.y / p.step_m)
			for ii: int in range(i0, i1 + 1):
				var i: int = posmod(ii, n) if p.closed else ii
				if i < 0 or i >= n:
					continue
				for k: int in range(maxi(floori(b.z / ROW_M), 0), mini(ceili(b.w / ROW_M), nw - 1) + 1):
					if RockRim._inside(s.uw, Vector2(ii * p.step_m, k * ROW_M), 0.9):
						grid[i * nw + k] = minf(grid[i * nw + k], s.top - 0.9)
		var du: float = BANK * p.step_m
		var dw: float = BANK * ROW_M
		for sweep: int in (4 if p.closed else 2):
			var fwd: bool = sweep % 2 == 0
			for t: int in n:
				var i: int = t if fwd else n - 1 - t
				var ip: int = (i - 1 if fwd else i + 1)
				if p.closed:
					ip = posmod(ip, n)
				for t2: int in nw:
					var k: int = t2 if fwd else nw - 1 - t2
					var g: float = grid[i * nw + k]
					if ip >= 0 and ip < n:
						g = minf(g, grid[ip * nw + k] + du)
					var kp: int = k - 1 if fwd else k + 1
					if kp >= 0 and kp < nw:
						g = minf(g, grid[i * nw + kp] + dw)
					grid[i * nw + k] = g

	## World (x, z) of (u, w): w metres back from the cap's front at u.
	func xz(p: RockCut.Profile, u: float, w: float) -> Vector2:
		return RockRim.point(p, u, RockRim.ip(p, u, front) - w)


## A point-in-polygon test with a margin (counter-clockwise outline): inside, or within `pad` of an edge.
static func _inside(poly: PackedVector2Array, q: Vector2, pad: float) -> bool:
	var m: int = poly.size()
	for k: int in m:
		var e: Vector2 = poly[(k + 1) % m] - poly[k]
		var l: float = e.length()
		if l < 1.0e-9:
			continue
		if (e.x * (q.y - poly[k].y) - e.y * (q.x - poly[k].x)) / l < -pad:
			return false
	return true


## A per-sample array of the profile at u (wrapping round a ring, clamped at an open end).
static func ip(p: RockCut.Profile, u: float, arr: PackedFloat32Array) -> float:
	var n: int = arr.size()
	var f: float = u / p.step_m
	if p.closed:
		f = fposmod(f, float(n))
		var i0: int = int(f) % n
		return lerpf(arr[i0], arr[(i0 + 1) % n], f - floor(f))
	f = clampf(f, 0.0, n - 1.0)
	var i: int = mini(int(f), n - 2)
	return lerpf(arr[i], arr[i + 1], f - i)


## The world point u along the profile's guide and v out from it (past an open end the guide runs straight on).
static func point(p: RockCut.Profile, u: float, v: float) -> Vector2:
	var n: int = p.size()
	var f: float = u / p.step_m
	var i0: int
	var i1: int
	var a: float
	var past: float = 0.0
	if p.closed:
		f = fposmod(f, float(n))
		i0 = int(f) % n
		i1 = (i0 + 1) % n
		a = f - floor(f)
	else:
		var fc: float = clampf(f, 0.0, n - 1.0)
		past = (f - fc) * p.step_m
		i0 = mini(int(fc), n - 2)
		i1 = i0 + 1
		a = fc - i0
	var q: Vector2 = p.line[i0].lerp(p.line[i1], a)
	var nn: Vector2 = p.normal[i0].lerp(p.normal[i1], a).normalized()
	var t: Vector2 = p.tangent[i0].lerp(p.tangent[i1], a).normalized()
	return q + nn * v + t * past


## The cap of a formation, from its (coarse, lite) plan and cut profile and the ground as it was; null when the wall is
## too low or no slab is left. `share` is the slab size as a share of the wall's median height, `bed_m` the step of
## the bedding planes the tops lie on.
static func layout(plan: RockCarvePlan, p: RockCut.Profile, height: TerrainGrid, share: float, bed_m: float) -> Cap:
	var n: int = plan.n_l
	var drop_med: float = _median(plan.drop_u)
	if share <= 0.0 or n < 4 or drop_med < MIN_DROP_M:
		return null
	var cap: Cap = Cap.new()
	cap.seed_value = plan.seed_value
	var rim_w: float = share * drop_med
	cap.rim_w = rim_w
	cap.w_clear = 1.3 * rim_w
	var rr: RandomNumberGenerator = RandomNumberGenerator.new()
	rr.seed = hash([plan.seed_value, 77])
	var ds: float = plan.ds
	# The top's front (where the face stands at the top's height), smoothed: the cap's front.
	var top_abs: PackedFloat32Array = PackedFloat32Array()
	var vt: PackedFloat32Array = PackedFloat32Array()
	top_abs.resize(n)
	vt.resize(n)
	for i: int in n:
		top_abs[i] = p.base[i] + p.top[i]
		vt[i] = p.wall[i] - p.tanb * (p.top[i] - p.foot_min)
	cap.front = plan._smooth(vt, 3.0 * ds)
	var draped: bool = plan.style.drape  # the spike's route (#2484): the plates are the carve's own (RockPlates)
	if draped:
		return null
	if draped:
		RockCarve.drape_profile(plan)
		cap.front = plan.brow_v
	var front: PackedFloat32Array = cap.front
	# The ground the cap lies on: the carved rock's own top behind the face, as far back as the carve reaches, then the
	# ground as it was (the guide runs along the middle of the wall, so the old slope lies under the rock's top). The
	# carve runs a block back, its top falling at the run slope, until the ground behind comes up to it, and where it
	# never does stops it where the ground behind falls below the top (RockCarve, #2462): so does the roof here.
	var deep: float = plan.style.deep
	var roof: PackedFloat32Array = PackedFloat32Array()
	roof.resize(n)
	for i: int in n:
		var vh: float = RockCarve._hill_behind(plan, i, front[i], plan.top_u[i] - 1.0, front[i])
		if is_finite(vh):
			roof[i] = vh
			continue
		roof[i] = front[i] - deep
		for k: int in range(plan.j0, -1, -1):
			var v: float = plan.v_of(k)
			if v < front[i] - 1.0 and plan.ground_at(i, k) < plan.top_u[i] - 1.0:
				roof[i] = maxf(roof[i], v)
				break
	var ground: Callable = func(u: float, v: float) -> float:
		var q: Vector2 = point(p, u, v)
		var g: float = height.sample(q.x, q.y)
		if v <= ip(p, u, roof):
			return g
		return maxf(g, ip(p, u, top_abs) - RockCarve.run_drop(plan, ip(p, u, front) - v))  # the rock's top, falling back
	# Behind the rim, where the ground first falls well below the top going back (a wall on a ridge).
	var stop: PackedFloat32Array = PackedFloat32Array()
	stop.resize(n)
	cap.bank.resize(n)
	# (Within the carve's depth the rock's own top is the ground, so the search starts behind it; past 2.5 slabs back
	# a fall no longer limits the cap.)
	for i: int in n:
		stop[i] = -INF
		var v: float = front[i] - maxf(6.0, deep)
		while v > front[i] - 2.5 * rim_w - 8.0:
			var q: Vector2 = point(p, i * ds, v)
			if height.sample(q.x, q.y) < top_abs[i] - 7.5:
				stop[i] = v
				break
			v -= 3.0
		var gb: float = ground.call(i * ds, front[i] - BANK_REACH_M)
		cap.bank[i] = clampf((gb - top_abs[i]) / BANK_REACH_M, BANK, BANK_MAX)
	cap.bank = plan._smooth(cap.bank, 3.0 * ds)
	# How far back the cap may reach at each sample.
	var ph: float = rr.randf_range(0.0, TAU)
	var wcap: PackedFloat32Array = PackedFloat32Array()
	wcap.resize(n)
	for i: int in n:
		wcap[i] = maxf(1.7 * rim_w * (0.8 + 0.3 * sin(i * ds * 0.01 + ph)), 12.0) * p.w[i]
	wcap = plan._smooth(wcap, 18.0)
	var wsq: PackedFloat32Array = _squeeze(p, front, rim_w, ds)
	var wback: PackedFloat32Array = PackedFloat32Array()
	wback.resize(n)
	var wmax: float = 0.0
	for i: int in n:
		if is_finite(plan.room_b[i]):
			wcap[i] = minf(wcap[i], maxf(0.45 * (plan.room_b[i] + 2.0 * front[i]), 0.0))
		wback[i] = INF
		if is_finite(stop[i]):
			wcap[i] = minf(wcap[i], maxf(0.8 * (front[i] - stop[i]) - 6.0, 0.0))
			wback[i] = front[i] - stop[i] - 3.0
		wcap[i] = minf(wcap[i], 0.8 * wsq[i])
		if draped:  # back to the box's back, wherever the ground lies
			wback[i] = INF
			wcap[i] = minf(maxf(1.7 * rim_w, 12.0), maxf(front[i] - plan.back_v[i], 0.0)) if p.w[i] >= 0.25 else 0.0
		wmax = maxf(wmax, wcap[i])
	wmax += 6.0
	# The slabs: a stack of a few large plates over the top, overlapping (#2470). The lowest lies at the face's top; each
	# one above is set back further from the face, reaches further back and stands a bed higher, and along the wall the
	# joints between plates are staggered from one level to the next. Cracks then cross them.
	var u_lo: float = plan.u_lo
	var u_hi: float = plan.u_hi
	var plates: Array[RockCarve.Cell] = []
	var level_of: PackedInt32Array = PackedInt32Array()
	for k: int in PLATE_LEVELS:
		var u: float = u_lo - rr.randf_range(0.2, 0.8) * PLATE_LONG * rim_w
		while u < u_hi:
			var long: float = rr.randf_range(0.7, 1.3) * PLATE_LONG * rim_w
			if k == 0 or rr.randf() < PLATE_KEEP:
				var w0: float = 1.2 + k * rr.randf_range(0.6, 1.0) * PLATE_STEP * rim_w
				var w1: float = w0 + rr.randf_range(0.8, 1.2) * PLATE_DEEP * rim_w
				var c: RockCarve.Cell = RockCarve.Cell.make(_plate(rr, u, u + long, w0, w1), rr.randf_range(0.0, 0.5),
						0.0)
				c.tag = plates.size()
				plates.append(c)
				level_of.append(k)
			u += long + rr.randf_range(-0.12, 0.05) * rim_w
	var work: RockCarve._Work = RockCarve._Work.new()
	work.setup(plan, plates)
	work.widest = 0.0
	for c: RockCarve.Cell in plates:
		var bx: Vector4 = ConvexSolid.box(c.p)
		work.widest = maxf(work.widest, bx.y - bx.x)
	for _k: int in plates.size():
		if rr.randf() < 0.5:
			var u0: float = rr.randf_range(u_lo, u_hi)
			var w0: float = rr.randf_range(1.2, wmax * 0.7)
			work.wander(rr, 1, w0, w0 + rr.randf_range(0.5, 1.6) * rim_w, u0, rr.randfn(0.0, 0.25), 0.2,
					Vector2(12.0, 30.0), u0 - 24.0, u0 + 24.0, Callable(), rr, CRACK_JIT_M, CRACK_BEV_M)
		else:
			var u0: float = rr.randf_range(u_lo, u_hi)
			var w0: float = rr.randf_range(1.2, wmax * 0.8)
			work.wander(rr, 0, u0, u0 + rr.randf_range(0.5, 1.8) * rim_w, w0, rr.randfn(0.0, 0.08), 0.1,
					Vector2(15.0, 36.0), w0 - 18.0, w0 + 18.0, Callable(), rr, CRACK_JIT_M, CRACK_BEV_M)
	cap.dip = Vector2(rr.randfn(0.0, DIP), rr.randfn(0.0, DIP))
	var guide: _Guide = _Guide.make(p)
	var cells: Array[RockCarve.Cell] = work.all()
	cells.sort_custom(func(a: RockCarve.Cell, b: RockCarve.Cell) -> bool:
		return ConvexSolid.area(a.p) > ConvexSolid.area(b.p))
	# A plate that does not fit (sheared round a bend, pinched, folded, fanned) is halved along the wall and tried again.
	var halve: Callable = func(c: RockCarve.Cell) -> bool:
		var bx: Vector4 = ConvexSolid.box(c.p)
		if bx.y - bx.x < 0.4 * rim_w:
			return false
		var um: float = 0.5 * (bx.x + bx.y)
		for part: PackedVector2Array in ConvexSolid.split(c.p, Vector2(1.0, 0.0), um):
			if part.size() >= 3:
				var h: RockCarve.Cell = RockCarve.Cell.make(part, c.d, c.bev)
				h.tag = c.tag
				cells.append(h)
		return true
	var big_top: Dictionary = {}
	var why: Dictionary = {}
	var gx0: float = -height.width_m() * 0.5 + EDGE_M
	var gz0: float = -height.length_m() * 0.5 + EDGE_M
	var length: float = u_hi - u_lo
	var ci: int = 0
	while ci < cells.size():
		var c: RockCarve.Cell = cells[ci]
		ci += 1
		var q0: PackedVector2Array = ConvexSolid.ccw(c.p)
		# No further back than the cap may reach anywhere along it.
		var bx0: Vector4 = ConvexSolid.box(q0)
		var cw: float = INF
		var us: float = bx0.x
		while us <= bx0.y + 0.01:
			cw = minf(cw, ip(p, clampf(us, u_lo, u_hi), wcap))
			us += 3.0
		q0 = ConvexSolid.split(q0, Vector2(0.0, 1.0), cw)[0]
		var ar: float = ConvexSolid.area(q0) if q0.size() >= 3 else 0.0
		if ar < MIN_AREA_M2:  # (a long plate the cap's reach cuts down somewhere along it is halved and tried again)
			if ar >= 0.5 * ConvexSolid.area(c.p) or not halve.call(c):
				why["small"] = int(why.get("small", 0)) + 1
			continue
		var um: float = ConvexSolid.centroid(q0).x
		var wm: float = ConvexSolid.centroid(q0).y
		var ext: float = 0.0
		for a: int in q0.size():
			for b: int in a:
				ext = maxf(ext, q0[a].distance_to(q0[b]))
		var sliver: bool = ar / ext < SLIVER * rim_w
		var q: PackedVector2Array = PackedVector2Array()
		for a: int in q0.size():
			var b: Vector2 = q0[(a + 1) % q0.size()]
			var ne: int = maxi(1, int(q0[a].distance_to(b) / DENSE_M))
			for t: int in ne:
				var x: Vector2 = q0[a].lerp(b, float(t) / ne)
				q.append(Vector2(x.x, maxf(x.y, 0.9)))
		var ridge: bool = false
		var fr_lo: float = INF
		var fr_hi: float = -INF
		var u_min: float = INF
		var u_max: float = -INF
		var squeezed: bool = false
		for x: Vector2 in q:
			ridge = ridge or x.y > ip(p, x.x, wback)
			squeezed = squeezed or x.y > ip(p, x.x, wsq)
			var f: float = ip(p, x.x, front)
			fr_lo = minf(fr_lo, f)
			fr_hi = maxf(fr_hi, f)
			u_min = minf(u_min, x.x)
			u_max = maxf(u_max, x.x)
		if ridge:
			why["ridge"] = int(why.get("ridge", 0)) + 1
			continue
		var xz: PackedVector2Array = PackedVector2Array()
		var cx: Vector2 = Vector2.ZERO
		for x: Vector2 in q:
			var w: Vector2 = cap.xz(p, x.x, x.y)
			xz.append(w)
			cx += w
		cx /= q.size()
		if cx.x < gx0 or cx.y < gz0 or cx.x > -gx0 or cx.y > -gz0:
			why["edge"] = int(why.get("edge", 0)) + 1
			continue
		if fr_hi - fr_lo > 0.35 * (u_max - u_min) + 6.0:
			if not halve.call(c):
				why["sheared"] = int(why.get("sheared", 0)) + 1
			continue
		if squeezed:
			if not halve.call(c):
				why["pinched"] = int(why.get("pinched", 0)) + 1
			continue
		var folded: int = 0
		for t: int in q.size():
			if _du(guide.nearest_u(xz[t]) - q[t].x, length, p.closed) > 15.0:
				folded += 1
		if folded > 0.4 * q.size():
			if not halve.call(c):
				why["fold"] = int(why.get("fold", 0)) + 1
			continue
		if _du(guide.nearest_u(cx) - um, length, p.closed) > 18.0:
			if not halve.call(c):
				why["other"] = int(why.get("other", 0)) + 1
			continue
		if ConvexSolid.area(ConvexSolid.ccw(xz)) > STRETCH * ar:  # fanned out behind a nose: a wedge, not a slab
			if not halve.call(c):
				why["fanned"] = int(why.get("fanned", 0)) + 1
			continue
		if draped:  # on the box's flat top, each level a bed higher
			var s_d: Slab = Slab.new()
			s_d.uw = q
			s_d.top = floorf((ip(p, um, top_abs) + RIM_OVER_M) / bed_m + 0.5) * bed_m + level_of[c.tag] * bed_m - c.d
			s_d.shows = true
			s_d.u = um
			s_d.bev = c.bev
			s_d.id = cap.slabs.size()
			cap.slabs.append(s_d)
			cap.back = maxf(cap.back, ConvexSolid.box(q).w)
			continue
		var g: PackedFloat32Array = PackedFloat32Array()
		for x: Vector2 in q:
			g.append(ground.call(x.x, ip(p, x.x, front) - x.y))
		g.append(ground.call(um, ip(p, um, front) - wm))
		var g_min: float = RockCarvePlan._min(g)
		var g_max: float = RockCarvePlan._max(g)
		var g_med: float = _median(g)
		# On the face's top (a bed over it), each level a bed higher.
		var want: float = ip(p, um, top_abs) + RIM_OVER_M
		var top: float = floorf(want / bed_m + 0.5) * bed_m + level_of[c.tag] * bed_m - c.d
		top = minf(top, g_min + STAND_M)
		if sliver and big_top.has(c.tag):
			top = big_top[c.tag] as float
		if not big_top.has(c.tag):
			big_top[c.tag] = top
		var t_rim: float = ip(p, um, top_abs)
		var lift: float = top - g_med
		if top < g_max - 24.0 or top < g_med - 9.0 or g_min < t_rim - 18.0 or lift < -3.0:
			why["sunk"] = int(why.get("sunk", 0)) + 1
			continue
		var s: Slab = Slab.new()
		s.uw = q
		s.top = top
		s.shows = lift > SHOW_LIFT_M
		s.u = um
		s.bev = c.bev
		s.id = cap.slabs.size()
		cap.slabs.append(s)
		cap.back = maxf(cap.back, ConvexSolid.box(q).w)
	if cap.slabs.is_empty():
		return null
	cap.set_meta(&"left_out", why)
	cap.build_grid(p)
	return cap


static func _du(d: float, length: float, closed: bool) -> float:
	var a: float = absf(d)
	return minf(a, absf(length - a)) if closed else a


## How far back from the cap's front at each sample the ground behind a bend of the wall is squeezed to half its
## spacing (INF where it never is within three slabs), the least over three samples either side.
static func _squeeze(p: RockCut.Profile, front: PackedFloat32Array, rim_w: float, ds: float) -> PackedFloat32Array:
	var n: int = front.size()
	var w0: PackedFloat32Array = PackedFloat32Array()
	w0.resize(n)
	w0.fill(INF)
	var w: float = 3.0 * rim_w
	while w > 0.0:
		for i: int in n:
			var j: int = (i + 1) % n if p.closed else mini(i + 1, n - 1)
			if j == i:
				continue
			var a: Vector2 = point(p, i * ds, front[i] - w)
			var b: Vector2 = point(p, j * ds, front[j] - w)
			if a.distance_to(b) / ds < 0.5:
				w0[i] = w
		w -= 4.5
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var m: float = INF
		for k: int in range(-3, 4):
			var j: int = posmod(i + k, n) if p.closed else clampi(i + k, 0, n - 1)
			m = minf(m, w0[j])
		out[i] = m
	return out


static func _median(a: PackedFloat32Array) -> float:
	if a.is_empty():
		return 0.0
	var s: PackedFloat32Array = a.duplicate()
	s.sort()
	return s[s.size() / 2]


## The guide's samples binned, for the u of the nearest point of the guide.
class _Guide:
	extends RefCounted
	const BIN_M: float = 24.0
	var p: RockCut.Profile = null
	var bins: Dictionary = {}

	static func make(prof: RockCut.Profile) -> _Guide:
		var g: _Guide = _Guide.new()
		g.p = prof
		for i: int in prof.size():
			var key: Vector2i = Vector2i(floori(prof.line[i].x / BIN_M), floori(prof.line[i].y / BIN_M))
			if not g.bins.has(key):
				g.bins[key] = PackedInt32Array()
			var l: PackedInt32Array = g.bins[key] as PackedInt32Array
			l.append(i)
			g.bins[key] = l
		return g

	func nearest_u(q: Vector2) -> float:
		var c: Vector2i = Vector2i(floori(q.x / BIN_M), floori(q.y / BIN_M))
		var best: float = INF
		var bi: int = -1
		for r: int in 12:
			for bz: int in range(c.y - r, c.y + r + 1):
				for bx: int in range(c.x - r, c.x + r + 1):
					if maxi(absi(bx - c.x), absi(bz - c.y)) != r:
						continue
					var key: Vector2i = Vector2i(bx, bz)
					if not bins.has(key):
						continue
					for j: int in bins[key] as PackedInt32Array:
						var d: float = p.line[j].distance_squared_to(q)
						if d < best:
							best = d
							bi = j
			if bi >= 0 and sqrt(best) < r * BIN_M:
				break
		return bi * p.step_m if bi >= 0 else INF


# --- the mesh ---

## Appends the slabs of `cap` whose middle lies in [u0, u1) to `out`, as the carve's blocks are (flat faces, bevels
## kept, faces wholly under the seabed left out), with vertices about `origin`. `style` gives the bevel and chip sizes.
static func mesh(p: RockCut.Profile, cap: Cap, style: RockCarveStyle, u0: float, u1: float, ground: Callable,
		origin: Vector3, out: RockMesh.Arrays) -> void:
	for s: Slab in cap.slabs:
		if s.u < u0 or s.u >= u1:
			continue
		for f: RockCarve.RockFace in slab_faces(p, cap, style, s):
			_append(f, p, cap, s, ground, origin, out)


## A slab's faces: its top (inset by the bevel, corners chipped), the bevel round it and its sides down into the silt.
static func slab_faces(p: RockCut.Profile, cap: Cap, style: RockCarveStyle, s: Slab) -> Array[RockCarve.RockFace]:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = hash([cap.seed_value, &"rim_slab", s.id])
	var xz: PackedVector2Array = PackedVector2Array()
	var cen: Vector2 = Vector2.ZERO
	for x: Vector2 in s.uw:
		var w: Vector2 = cap.xz(p, x.x, x.y)
		xz.append(w)
		cen += w
	cen /= xz.size()
	var n: int = xz.size()
	var r_mean: float = 0.0
	for w: Vector2 in xz:
		r_mean += w.distance_to(cen)
	r_mean /= n
	var bw: float = minf(maxf(s.bev, r.randf_range(style.bevel.x, style.bevel.y)) * BEVEL_SCALE, 0.08 * r_mean)
	var chip: PackedFloat32Array = PackedFloat32Array()
	chip.resize(n)
	for a: int in n:
		var e0: Vector2 = xz[a] - xz[a - 1]
		var e1: Vector2 = xz[(a + 1) % n] - xz[a]
		var cr: float = absf(e0.cross(e1)) / (e0.length() * e1.length() + 1.0e-9)
		if cr > 0.25 and r.randf() < style.chip:
			chip[a] = r.randf_range(style.chip_size.x, style.chip_size.y) * CHIP_SCALE
	var top_pts: PackedVector2Array = PackedVector2Array()  # the top's outline, inset
	var ring: PackedVector2Array = PackedVector2Array()  # the edge below it
	var ring_chip: Array[bool] = []
	var ring_w: PackedFloat32Array = PackedFloat32Array()  # how far back each lies
	for a: int in n:
		var pt: Vector2 = xz[a]
		var inw: Vector2 = (cen - pt).normalized()
		if chip[a] > 0.0:
			var e0: Vector2 = xz[a - 1] - pt
			var e1: Vector2 = xz[(a + 1) % n] - pt
			var s0: float = minf(chip[a], 0.4 * e0.length())
			var s1: float = minf(chip[a], 0.4 * e1.length())
			var a0: Vector2 = pt + e0.normalized() * s0
			var a1: Vector2 = pt + e1.normalized() * s1
			top_pts.append(a0 + inw * bw)
			top_pts.append(a1 + inw * bw)
			ring.append(a0)
			ring.append(a1)
			ring_chip.append(true)
			ring_chip.append(false)
			ring_w.append(s.uw[a].y)
			ring_w.append(s.uw[a].y)
		else:
			top_pts.append(pt + inw * bw)
			ring.append(pt)
			ring_chip.append(false)
			ring_w.append(s.uw[a].y)
	var hy: Callable = func(q: Vector2) -> float: return s.top + (q - cen).dot(cap.dip)
	# Draped (#2484): each corner falls at the run slope with how far back it lies (its own outline's w).
	var tn: float = tan(deg_to_rad(style.run_slope_deg)) if style.drape else 0.0
	# On the box a plate's sides need only reach under the box's top (they would show on the face below the brow).
	var side: float = SIDE_M
	if style.drape:
		side = clampf(s.top - ip(p, s.u, p.base) - ip(p, s.u, p.top) + 1.5, 1.5, SIDE_M)
	var m: int = top_pts.size()
	var tp: PackedVector3Array = PackedVector3Array()
	var md: PackedVector3Array = PackedVector3Array()
	var lo: PackedVector3Array = PackedVector3Array()
	for k: int in m:
		var dk: float = tn * ring_w[k]
		tp.append(Vector3(top_pts[k].x, (hy.call(top_pts[k]) as float) - dk, top_pts[k].y))
		md.append(Vector3(ring[k].x, (hy.call(ring[k]) as float) - bw - dk, ring[k].y))
		lo.append(md[k] - Vector3(0.0, side, 0.0))
	var centre: Vector3 = Vector3(cen.x, s.top - 0.5 * side, cen.y)
	var faces: Array[RockCarve.RockFace] = []
	faces.append(_face(tp, centre, false))
	for a: int in m:
		var b: int = (a + 1) % m
		if ring_chip[a]:
			# A chip: a slanting face down from the cut corner.
			var ch: float = ring[a].distance_to(ring[b]) * 0.7
			var la: Vector3 = md[a] - Vector3(0.0, ch, 0.0)
			var lb: Vector3 = md[b] - Vector3(0.0, ch, 0.0)
			var mid: Vector3 = 0.5 * (la + lb)
			var out2: Vector2 = (Vector2(mid.x, mid.z) - cen).normalized() * ch * 0.6
			mid += Vector3(out2.x, 0.0, out2.y)
			faces.append(_face(PackedVector3Array([tp[a], tp[b], md[b], md[a]]), centre, true))
			faces.append(_face(PackedVector3Array([md[a], md[b], mid]), centre, true))
			faces.append(_face(PackedVector3Array([md[a], mid, lo[a]]), centre, false))
			faces.append(_face(PackedVector3Array([mid, md[b], lo[b]]), centre, false))
			faces.append(_face(PackedVector3Array([mid, lo[b], lo[a]]), centre, false))
		else:
			faces.append(_face(PackedVector3Array([tp[a], tp[b], md[b], md[a]]), centre, true))
			faces.append(_face(PackedVector3Array([md[a], md[b], lo[b], lo[a]]), centre, false))
	# Bevel coordinates: along the edge in metres, across from the top (0) to the side (1).
	var along: float = 0.0
	for f: RockCarve.RockFace in faces:
		if not f.bevel or f.world.size() != 4:
			continue
		var l: float = f.world[0].distance_to(f.world[1])
		f.bevel_uv = PackedVector2Array([Vector2(along, 0.0), Vector2(along + l, 0.0), Vector2(along + l, 1.0),
				Vector2(along, 1.0)])
		along += l
	return faces


## A face from its corners, wound counter-clockwise about its outward normal (away from `centre`).
static func _face(pts: PackedVector3Array, centre: Vector3, bevel: bool) -> RockCarve.RockFace:
	var f: RockCarve.RockFace = RockCarve.RockFace.new()
	var nrm: Vector3 = Vector3.ZERO
	var c: Vector3 = Vector3.ZERO
	for k: int in pts.size():
		var a: Vector3 = pts[k]
		var b: Vector3 = pts[(k + 1) % pts.size()]
		nrm += Vector3((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y))
		c += a
	c /= pts.size()
	if nrm.dot(c - centre) < 0.0:
		pts.reverse()
		nrm = -nrm
	f.world = pts
	f.normal = nrm.normalized()
	f.bevel = bevel
	return f


static func _append(f: RockCarve.RockFace, p: RockCut.Profile, cap: Cap, s: Slab, ground: Callable,
		origin: Vector3, out: RockMesh.Arrays) -> void:
	var n: int = f.world.size()
	if n < 3:
		return
	var has_ground: bool = ground.is_valid()
	var hs: PackedFloat32Array = PackedFloat32Array()
	hs.resize(n)
	var buried: bool = has_ground
	for k: int in n:
		var w: Vector3 = f.world[k]
		hs[k] = w.y - (ground.call(w.x, w.z) as float) if has_ground else 1.0e6
		buried = buried and hs[k] < -RockMesh.BURIED_M
	if buried:
		out.buried += 1
		return
	out.faces += 1
	var seed_f: float = float(posmod(hash([cap.seed_value, &"rim_seed", s.id]), 1000)) / 999.0
	var crack: float = clampf(sqrt(ConvexSolid.area(s.uw)) / RockMesh.CRACK_SCALE_M, 0.0, 1.0)
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = hash([cap.seed_value, &"rim_wear", s.id, out.faces])
	var wear: float = r.randf_range(0.55, 1.0) if f.bevel else 0.0
	# The bedding frame: along the guide where the slab lies, and height over the wall's base there.
	var i: int = clampi(roundi(s.u / p.step_m), 0, p.size() - 1)
	var t: Vector2 = p.tangent[i]
	var org: Vector2 = cap.xz(p, s.u, 0.0)
	var base: float = p.base[i]
	var nb: float = -ConvexSolid.centroid(s.uw).y
	var base_idx: int = out.vertex.size()
	for k: int in n:
		var w: Vector3 = f.world[k]
		var low: float = 1.0 - smoothstep(0.0, RockMesh.SEABED_SHADE_M, hs[k])
		var down: float = maxf(-f.normal.y, 0.0)
		var occ: float = 1.0 - (1.0 - 0.5 * low) * (1.0 - 0.4 * down)
		out.vertex.append(w - origin)
		out.normal.append(f.normal)
		out.uv.append(Vector2(s.u + (Vector2(w.x, w.z) - org).dot(t), w.y - base))
		out.uv2.append(f.bevel_uv[k] if f.bevel_uv.size() == n else Vector2.ZERO)
		out.color.append(Color(wear, 0.0, seed_f, crack))
		out.custom0.append_array(PackedFloat32Array([clampf(occ, 0.0, 1.0), 0.0, hs[k], nb]))
	for k: int in range(1, n - 1):
		if (f.world[k] - f.world[0]).cross(f.world[k + 1] - f.world[0]).length() < 2.0 * RockMesh.SLIVER_M2:
			continue
		out.index.append_array(PackedInt32Array([base_idx, base_idx + k + 1, base_idx + k]))


## A plate's outline: a squarish round over (u0, w0)..(u1, w1), its edge a little uneven; convex, counter-clockwise.
static func _plate(rr: RandomNumberGenerator, u0: float, u1: float, w0: float, w1: float) -> PackedVector2Array:
	var cu: float = 0.5 * (u0 + u1)
	var cw: float = 0.5 * (w0 + w1)
	var pts: PackedVector2Array = PackedVector2Array()
	var n: int = 16
	for t: int in n:
		var a: float = TAU * (t + rr.randf_range(-0.3, 0.3)) / n
		var x: float = signf(cos(a)) * pow(absf(cos(a)), 0.3)
		var y: float = signf(sin(a)) * pow(absf(sin(a)), 0.3)
		var j: float = rr.randf_range(0.9, 1.0)
		pts.append(Vector2(cu + 0.5 * (u1 - u0) * x * j, cw + 0.5 * (w1 - w0) * y * j))
	var h: PackedVector2Array = Geometry2D.convex_hull(pts)
	h.resize(h.size() - 1)
	return ConvexSolid.ccw(h)
