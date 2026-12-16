class_name RockCarve
extends RefCounted
## The carve of one rock formation (M36.2, #2410), ported from `build` in `tools/cliff_spike/cliff4.py` (#2302).
##
## **Cells** ([method cells]): the slab between the foot and the top of the face, in the flat (u along the guide, y up)
## plane, tiled into convex cells by cuts that wander: big blocks broken out from above between master columns, then
## the bedding planes in runs, weak beds set back, joints in sets per group of beds, long slanted cracks and runnels.
## Each cell has a depth (how far its face is set back) and a small tilt. One pass over the whole formation, from its
## seed, so it is the same however the blocks are later built.
##
## **Blocks** ([method blocks]): each cell as a prism with a flat, slightly tilted face, chipped and bevelled where
## its edges stand proud, bent by one smooth displacement of the whole face and carried to the world along the guide.
## Built for any stretch of u, so the game can build a formation near the camera a stretch at a time (M36.5); each
## cell's randomness comes from the formation seed and the cell's index, never from the order cells are built in.

## Bucket width along u for finding cells near a cut, metres.
const BUCKET_M: float = 8.0
## A slab piece is no wider than this before the cuts.
const PIECE_MAX_M: float = 40.0
## Spacing of the knots the slab's outline runs through.
const KNOT_M: float = 12.0
## How far past the point where the hill comes up to a block's top the block runs on into it, and the furthest back
## from its face that point is looked for.
const HILL_PAST_M: float = 2.0
const HILL_REACH_M: float = 150.0
## The most the ground may dip on the way back to the hill before the block no longer runs on into it.
const HILL_DIP_M: float = 3.0
## How far behind its brow a draped box stops where its fallen top never meets the ground (#2484).
const DRAPE_FIN_M: float = 6.0
## A step's exposed side (#2484, [method step_side]): bands of height its beds' values vary over, how far a side
## recedes per metre back (least, most), and the furthest back the recession starts.
const STEP_BAND_M: float = 2.5
const STEP_RECEDE: Vector2 = Vector2(0.25, 1.4)
const STEP_START_M: float = 18.0


## One cell of the face in the (u, y) plane.
class Cell:
	extends RefCounted
	var p: PackedVector2Array = PackedVector2Array()
	## How far its face is set back.
	var d: float = 0.0
	## A bevel at least this wide (cracks ask for a wider one).
	var bev: float = 0.0
	## Tilt of its face across and up.
	var tu: float = 0.0
	var ty: float = 0.0
	var m: Vector2 = Vector2.ZERO
	var bucket: int = -1
	## Carried to the parts it is cut into (the rim cap marks the slab a piece came from, [RockRim]).
	var tag: int = -1

	static func make(poly: PackedVector2Array, depth: float, bevel: float) -> Cell:
		var c: Cell = Cell.new()
		c.p = poly
		c.d = depth
		c.bev = bevel
		c.m = ConvexSolid.centroid(poly)
		return c


## A smooth 0..1 field over (u, y): a few sine waves (the prototype's `field`). Round a ring the waves along u are
## whole numbers of turns, so the field meets itself.
class NoiseField:
	extends RefCounted
	var k: Array[Vector3] = []
	var n: int = 5

	static func make(rng: RandomNumberGenerator, plan: RockCarvePlan, count: int = 5, lu: float = 60.0,
			ly: float = 18.0) -> NoiseField:
		var f: NoiseField = NoiseField.new()
		f.n = count
		for i: int in count:
			var a: float
			if plan.closed:
				a = maxf(1.0, roundf(rng.randf_range(0.5, 2.0) / lu * plan.length_m)) / plan.length_m
			else:
				a = rng.randf_range(0.5, 2.0) / lu
			var b: float = rng.randf_range(0.5, 2.0) / ly
			f.k.append(Vector3(a, b, rng.randf_range(0.0, 6.28)))
		return f

	func at(u: float, y: float) -> float:
		var s: float = 0.0
		for q: Vector3 in k:
			s += sin(TAU * (q.x * u + q.y * y) + q.z)
		return clampf(0.5 + s / (n * 0.9), 0.0, 1.0)


## The cells and what the blocks need of the carve.
class Cells:
	extends RefCounted
	var plan: RockCarvePlan = null
	var list: Array[Cell] = []
	## Weathering strength by kind (&"B" beds, &"M" massive chips, &"E" eroded rounding, &"F" flutes): a NoiseField,
	## or null for full strength everywhere.
	var weather: Dictionary = {}
	## The smooth bend of the whole face: per warp, n waves of (ku, ky, phase).
	var warps: Array[PackedVector3Array] = []
	var bend_amp: float = 1.0
	## The cells in buckets along u, by index into [member list]; and the widest cell.
	var buckets: Array[PackedInt32Array] = []
	var widest: float = 0.0
	## Per cell, how its block runs back ([method RockCarve.runs]): (v of its face, how far back it runs, 1 where a
	## limit cut it short, the v where its top starts falling at the run slope).
	var runs: PackedVector4Array = PackedVector4Array()
	## The drape (#2484), per guide sample: v of the brow (the rearmost of the face at its top), behind which everything
	## falls at the run slope, and v of the box's back, where the fallen top has passed under the ground. Empty when the
	## style does not drape.
	var brow_v: PackedFloat32Array = PackedFloat32Array()
	var back_v: PackedFloat32Array = PackedFloat32Array()
	## The cap plates on the draped box ([RockPlates]); empty when the style does not drape.
	var plates: Array = []

	## Weathering strength of `kind` at (u, y), 0..1.
	func w(kind: StringName, u: float, y: float) -> float:
		var f: NoiseField = weather.get(kind) as NoiseField
		return 1.0 if f == null else RockCarve.sm(f.at(u, y), 0.3, 0.72)

	## A point of the (u, y) plane after the smooth bend.
	func bend(x: Vector2) -> Vector2:
		var a: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
		for wi: int in 4:
			var s: float = 0.0
			for q: Vector3 in warps[wi]:
				s += sin(q.x * (x.x - plan.u_lo) + q.y * x.y + q.z)
			a[wi] = s / warps[wi].size() * 1.7
		return x + bend_amp * Vector2(0.75 * a[0] + 1.3 * a[2], 0.75 * a[1] + 1.3 * a[3])

	## Indices of cells whose centroid u lies in [a, b].
	func near(a: float, b: float) -> PackedInt32Array:
		var out: PackedInt32Array = PackedInt32Array()
		var i0: int = clampi(floori((a - plan.u_lo) / BUCKET_M), 0, buckets.size() - 1)
		var i1: int = clampi(floori((b - plan.u_lo) / BUCKET_M), 0, buckets.size() - 1)
		for bi: int in range(i0, i1 + 1):
			out.append_array(buckets[bi])
		return out

	func index() -> void:
		var nb: int = maxi(1, ceili((plan.u_hi - plan.u_lo) / BUCKET_M) + 1)
		buckets.clear()
		buckets.resize(nb)
		for bi: int in nb:
			buckets[bi] = PackedInt32Array()
		widest = 0.0
		for ci: int in list.size():
			var c: Cell = list[ci]
			var bi: int = clampi(floori((c.m.x - plan.u_lo) / BUCKET_M), 0, nb - 1)
			c.bucket = bi
			buckets[bi].append(ci)
			var b: Vector4 = ConvexSolid.box(c.p)
			widest = maxf(widest, b.y - b.x)


## smoothstep from a to b, clamped.
static func sm(x: float, a: float, b: float) -> float:
	var t: float = clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Share of [lo, hi] that [a, b] covers.
static func over(lo: float, hi: float, a: float, b: float) -> float:
	return maxf(0.0, minf(hi, b) - maxf(lo, a)) / maxf(hi - lo, 1.0e-6)


# --- the cells ---

## A working set of cells with buckets along u, rebuilt lazily while cuts run.
class _Work:
	extends RefCounted
	var plan: RockCarvePlan = null
	var buckets: Array = []  # Array of Array[Cell]
	var widest: float = 0.0

	func setup(p: RockCarvePlan, cells: Array[Cell]) -> void:
		plan = p
		var nb: int = maxi(1, ceili((p.u_hi - p.u_lo) / BUCKET_M) + 1)
		buckets.resize(nb)
		for bi: int in nb:
			buckets[bi] = []
		for c: Cell in cells:
			add(c)

	func add(c: Cell) -> void:
		c.m = ConvexSolid.centroid(c.p)
		var bi: int = clampi(floori((c.m.x - plan.u_lo) / BUCKET_M), 0, buckets.size() - 1)
		c.bucket = bi
		(buckets[bi] as Array).append(c)
		var b: Vector4 = ConvexSolid.box(c.p)
		widest = maxf(widest, b.y - b.x)

	func remove(c: Cell) -> void:
		(buckets[c.bucket] as Array).erase(c)

	## Cells whose centroid u lies in [a, b], in bucket order.
	func near(a: float, b: float) -> Array[Cell]:
		var out: Array[Cell] = []
		var i0: int = clampi(floori((a - plan.u_lo) / BUCKET_M), 0, buckets.size() - 1)
		var i1: int = clampi(floori((b - plan.u_lo) / BUCKET_M), 0, buckets.size() - 1)
		for bi: int in range(i0, i1 + 1):
			for c: Variant in buckets[bi] as Array:
				out.append(c as Cell)
		return out

	func all() -> Array[Cell]:
		return near(plan.u_lo - 1.0, plan.u_hi + 1.0)

	## Splits every picked cell the line n.x = h crosses by more than 0.35 m each side, unless a part would be too
	## thin. A part's depth gains up to `jit` (drawn from `jrng`) and its bevel is at least `bev`.
	func cut(cands: Array[Cell], n: Vector2, h: float, pick: Callable, jrng: RandomNumberGenerator = null,
			jit: float = 0.0, bev: float = 0.0) -> void:
		var len_n: float = n.length()
		var nn: Vector2 = n / len_n
		var hh: float = h / len_n
		for c: Cell in cands:
			var lo: float = INF
			var hi: float = -INF
			for q: Vector2 in c.p:
				var d: float = q.dot(nn) - hh
				lo = minf(lo, d)
				hi = maxf(hi, d)
			if not (lo < -0.35 and hi > 0.35) or not (pick.call(c) as bool):
				continue
			var parts: Array[PackedVector2Array] = ConvexSolid.split(c.p, nn, hh)
			if parts[0].size() < 3 or parts[1].size() < 3 or ConvexSolid.thin(parts[0]) or ConvexSolid.thin(parts[1]):
				continue
			remove(c)
			for part: PackedVector2Array in parts:
				var k: Cell = Cell.make(part, c.d, c.bev)
				k.tu = c.tu
				k.ty = c.ty
				k.tag = c.tag
				if jrng != null:
					k.d = c.d + jrng.randf_range(0.0, jit)
					k.bev = maxf(c.bev, bev)
				add(k)

	## A cut that wanders: straight pieces from a to b along one axis (0: u, a bedding-like line; 1: y, a joint-like
	## line), each at its own slope, so the line kinks from cell to cell. `at` is where it starts across; lo..hi is its
	## reach across. Steps and slopes come from `rng`.
	func wander(rng: RandomNumberGenerator, axis: int, a: float, b: float, at: float, trend: float, kink: float,
			step: Vector2, lo: float, hi: float, sel: Callable = Callable(), jrng: RandomNumberGenerator = null,
			jit: float = 0.0, bev: float = 0.0) -> void:
		var x: float = a
		var pos: float = at
		while x < b - 0.5:
			var x1: float = minf(b, x + rng.randf_range(step.x, step.y))
			var slope: float = trend + rng.randfn(0.0, kink)
			var n: Vector2
			var h: float = pos - slope * x
			var cands: Array[Cell]
			var pick: Callable
			if axis == 0:
				n = Vector2(-slope, 1.0)
				cands = near(x, x1)
				pick = func(c: Cell) -> bool:
					if not (x <= c.m.x and c.m.x < x1):
						return false
					var bx: Vector4 = ConvexSolid.box(c.p)
					return RockCarve.over(bx.z, bx.w, lo, hi) > 0.0 and (not sel.is_valid() or sel.call(c) as bool)
			else:
				n = Vector2(1.0, -slope)
				cands = near(lo - widest, hi + widest)
				pick = func(c: Cell) -> bool:
					if not (x <= c.m.y and c.m.y < x1):
						return false
					var bx: Vector4 = ConvexSolid.box(c.p)
					return RockCarve.over(bx.x, bx.y, lo, hi) > 0.0 and (not sel.is_valid() or sel.call(c) as bool)
			cut(cands, n, h, pick, jrng, jit, bev)
			pos += slope * (x1 - x)
			x = x1


## The formation's cells, from its plan and seed.
static func cells(plan: RockCarvePlan) -> Cells:
	var q: RockCarveStyle = plan.style
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, &"carve"])
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = hash([plan.seed_value, q.style_name])
	var out: Cells = Cells.new()
	out.plan = plan
	var work: _Work = _Work.new()
	work.setup(plan, _slab(plan))
	var u_lo: float = plan.u_lo
	var u_hi: float = plan.u_hi
	var t_top: float = plan.top_max

	# The big shape: blocks broken out from above between master columns, and buttresses.
	var lifts: PackedFloat32Array = PackedFloat32Array([plan.y0])
	while lifts[lifts.size() - 1] < t_top + 6.0:
		lifts.append(lifts[lifts.size() - 1] + rng.randf_range(3.0, 7.0))
	var cols: PackedFloat32Array = PackedFloat32Array([u_lo])
	while cols[cols.size() - 1] < u_hi:
		cols.append(cols[cols.size() - 1] + rng.randf_range(q.master.x, q.master.y))
	var nl: int = lifts.size() - 1
	var nc: int = cols.size() - 1
	var rects: Array[PackedFloat32Array] = []
	# The prototype draws 4 buttresses and `cuts` breakouts for a 180 m face: here as many per 180 m of guide.
	var per: float = maxf(1.0, (u_hi - u_lo) / 180.0)
	for _i: int in roundi(4 * per):
		var j0: int = rng.randi_range(0, nc - 1)
		var j1: int = mini(nc, j0 + rng.randi_range(1, 3))
		rects.append(PackedFloat32Array([cols[j0], cols[j1], -1.0e9, 1.0e9, rng.randf_range(q.buttress.x, q.buttress.y)]))
	for _i: int in roundi(q.cuts * per):
		var j0: int = rng.randi_range(0, nc - 1)
		var j1: int = mini(nc, j0 + rng.randi_range(1, 3))
		var big: bool = rng.randf() < 0.35
		var kb: int = rng.randi_range(int(nl * (0.55 if big else 0.25)), nl - 1)
		var amt: Vector2 = q.setback if big else q.ledge
		rects.append(PackedFloat32Array([cols[j0], cols[j1], lifts[kb], 1.0e9, rng.randf_range(amt.x, amt.y)]))
	var dens: NoiseField = NoiseField.make(rng, plan)
	for rc: PackedFloat32Array in rects:
		var ua: float = rc[0]
		var ub: float = rc[1]
		var ya: float = rc[2]
		var yb: float = rc[3]
		var yl: float = maxf(ya, plan.y0)
		for uu: float in [ua, ub]:
			work.wander(rng, 1, yl, t_top + 1.0, uu, rng.randfn(0.0, 0.12), 0.14, Vector2(4.0, 10.0), uu - 6.0, uu + 6.0)
		if ya > -1.0e8:
			work.wander(rng, 0, ua - 2.0, ub + 2.0, ya, rng.randfn(0.0, 0.03), 0.05, Vector2(6.0, 14.0), ya - 3.0, ya + 3.0)
		for c: Cell in work.near(ua, ub):
			if ua < c.m.x and c.m.x < ub and ya < c.m.y and c.m.y < yb:
				c.d += rc[4]
	# Never back under the slope: the room at a height, from the mean slope there.
	for c: Cell in work.all():
		c.d = minf(c.d, maxf((c.m.y - plan.ip(c.m.x, plan.yq_u)) * 1.25 + 2.0, 0.0))
	_no_deep_undercut(work)

	# The weathering, each kind with its own strength from place to place.
	if q.mix:
		for kind: StringName in [&"B", &"M", &"E", &"F"]:
			out.weather[kind] = NoiseField.make(r, plan, 4, 70.0, 22.0)
	var band: NoiseField = NoiseField.make(r, plan, 5, 40.0, 9.0)
	var wk: NoiseField = NoiseField.make(r, plan, 5, 45.0, 8.0)
	var beds: PackedFloat32Array = PackedFloat32Array([plan.y0])
	var weak: PackedFloat32Array = PackedFloat32Array()
	while beds[beds.size() - 1] < t_top:
		var thick: float
		if r.randf() < q.thin_share:
			thick = r.randf_range(q.thin.x, q.thin.y)
		else:
			thick = r.randf_range(q.bed.x, q.bed.y)
		beds.append(beds[beds.size() - 1] + thick)
		weak.append(r.randf_range(q.weak.x, q.weak.y) if r.randf() < q.weak_share else 0.0)
	# A bedding plane shows in runs, not end to end.
	for bi: int in range(1, beds.size() - 1):
		var yb: float = beds[bi]
		var a: int = -1
		for i: int in plan.n_l + 1:
			var on: bool = i < plan.n_l and sm(band.at(plan.us[i], yb), 0.38, 0.6) > 0.5
			if on and a < 0:
				a = i
			elif not on and a >= 0:
				var ua: float = plan.us[a]
				var ub: float = plan.us[mini(i, plan.n_l - 1)]
				a = -1
				if ub - ua < 6.0:
					continue
				work.wander(r, 0, ua, ub, yb + r.randfn(0.0, 0.4), r.randfn(0.0, 0.025), 0.05, Vector2(5.0, 14.0),
						yb - 2.5, yb + 2.5, Callable(), r, q.inset * 0.6)
	# Weak beds retreat, in stretches.
	for c: Cell in work.all():
		var b: int = clampi(beds.bsearch(c.m.y) - 1, 0, weak.size() - 1)
		var bx: Vector4 = ConvexSolid.box(c.p)
		if weak[b] > 0.0 and bx.w - bx.z < 1.7 * (beds[b + 1] - beds[b]) and wk.at(c.m.x, c.m.y) > 0.42:
			c.d += weak[b] * out.w(&"B", c.m.x, c.m.y)
	# Joints, their own set for each group of beds.
	var gi: int = 0
	while gi < beds.size() - 1:
		var gj: int = mini(beds.size() - 1, gi + r.randi_range(1, 4))
		var ya: float = beds[gi]
		var yb: float = beds[gj]
		var ym: float = (ya + yb) / 2.0
		var set_lean: float = r.randfn(0.0, 0.14)
		var u: float = u_lo + r.randf_range(0.0, 8.0)
		while u < u_hi:
			if r.randf() < 0.25 + 0.7 * dens.at(u, ym):
				work.wander(r, 1, ya, yb, u, set_lean + r.randfn(0.0, 0.08), 0.16, Vector2(2.5, 7.0), u - 5.0, u + 5.0,
						Callable(), r, q.inset * 0.6)
			u += r.randf_range(q.joint.x, q.joint.y) * (2.4 - 1.9 * dens.at(u, ym))
		gi = gj
	# Long slanted cracks, as many per 180 m of guide as the style gives for one face.
	for _i: int in roundi(q.cracks * per):
		var u0: float = r.randf_range(u_lo, u_hi)
		var lean: float = r.randfn(0.0, 0.3)
		var ya: float = plan.ip(u0, plan.ft_u) + r.randf_range(0.0, 10.0)
		var yb: float = ya + r.randf_range(10.0, 35.0)
		work.wander(r, 1, ya, yb, u0, lean, 0.22, Vector2(3.0, 8.0), u0 - 12.0, u0 + 12.0, Callable(), r, 0.12, 0.3)
	# Runnels: narrow strips set back, where the rock flutes.
	if q.flutes > 0.0:
		var f2: NoiseField = NoiseField.make(r, plan, 5, 30.0, 20.0)
		var fl: Callable = func(c: Cell) -> bool:
			return sm(f2.at(c.m.x, c.m.y), 0.35, 0.6) * out.w(&"F", c.m.x, c.m.y) > 0.5
		var u: float = u_lo + 2.0
		var reach: float = t_top * 0.2
		while u < u_hi - 2.0:
			var wr: float = r.randf_range(0.7, 1.5)
			var dep: float = r.randf_range(0.3, 1.0)
			var lean: float = r.randfn(0.0, 0.03)
			var slack: float = work.widest + absf(lean) * reach + 2.0
			for h: float in [u, u + wr]:
				work.cut(work.near(h - slack, h + slack), Vector2(1.0, lean), h, fl)
			for c: Cell in work.near(u - slack, u + wr + slack):
				var bx: Vector4 = ConvexSolid.box(c.p)
				var along: float = c.m.x - lean * c.m.y
				if bx.y - bx.x < wr + 0.5 and u - 0.2 < along and along < u + wr + 0.2 and fl.call(c) as bool:
					c.d += dep
			u += wr + r.randf_range(1.5, 4.5)

	if not plan.seg_lo.is_empty():
		_step_ends(plan, work)
	# Each cell's face: counter-clockwise, and a small tilt.
	for c: Cell in work.all():
		c.p = ConvexSolid.ccw(c.p)
		c.m = ConvexSolid.centroid(c.p)
		var span: float = sqrt(ConvexSolid.area(c.p))
		var lim: float = 1.0 / maxf(span, 1.0)
		c.tu = clampf(r.randfn(0.0, q.tilt.x), -lim, lim)
		c.ty = clampf(r.randfn(0.015, q.tilt.y), -lim, lim)
		out.list.append(c)
	# The cuts are bent: one smooth displacement of the whole face, so every line curves and deflects, long ones most.
	for lam: float in [8.0, 8.0, 22.0, 22.0]:
		var waves: PackedVector3Array = PackedVector3Array()
		for _k: int in 5:
			var ang: float = r.randf_range(0.0, 6.283)
			var ph: float = r.randf_range(0.0, 6.283)
			var kk: float = 6.283 / (lam * r.randf_range(0.6, 1.6))
			var ku: float = kk * cos(ang)
			if plan.closed:
				ku = roundf(ku * plan.length_m / TAU) * TAU / plan.length_m
			waves.append(Vector3(ku, kk * sin(ang), ph))
		out.warps.append(waves)
	out.bend_amp = q.bend
	out.index()
	if q.drape:
		drape(out)
		out.plates = RockPlates.layout(out)
	runs(out)
	return out


## How far the drape lowers a point at (u, v) of the formation's frame: nothing in front of the brow, the run slope
## behind it.
static func drop(plan: RockCarvePlan, u: float, v: float) -> float:
	if plan.brow_v.is_empty():
		return 0.0
	return tan(deg_to_rad(plan.style.run_slope_deg)) * maxf(plan.ip(u, plan.brow_v) - v, 0.0)


## The drape's profiles (#2484), from the plan alone so the rim cap shares them ([method RockRim.layout]): the brow at
## each sample (where the face stands at the top's height, smoothed, as the cap's front), and the box's back, a little
## past where the top, fallen at the run slope behind the brow, has gone under the ground (looked for out to
## [constant HILL_REACH_M]). Where the ground falls away under the box's own bottom first (a fin) the box stops there,
## and where neither happens [constant DRAPE_FIN_M] behind the brow. The back takes the deepest within a few metres
## either side, so neighbouring blocks never stop short of each other. Kept on the plan.
static func drape_profile(plan: RockCarvePlan) -> void:
	if not plan.brow_v.is_empty():
		return
	var n: int = plan.n_l
	var vt: PackedFloat32Array = PackedFloat32Array()
	vt.resize(n)
	for i: int in n:
		vt[i] = plan.wall_u[i] - plan.tanb * (plan.top_slab[i] - plan.foot)
	var brow: PackedFloat32Array = plan._smooth(vt, 3.0 * plan.ds)
	var tn: float = tan(deg_to_rad(plan.style.run_slope_deg))
	var back: PackedFloat32Array = PackedFloat32Array()
	back.resize(n)
	for i: int in n:
		var u: float = plan.us[i]
		var top: float = plan.top_slab[i]
		var bot: float = plan.bot_slab[i]
		var b: float = brow[i] - DRAPE_FIN_M
		var v: float = brow[i] - 1.0
		while v > brow[i] - HILL_REACH_M:
			var g: float = plan.nat(u, v)
			if top - tn * (brow[i] - v) <= g:
				b = v - HILL_PAST_M
				break
			if g < bot - tn * (brow[i] - v) + 2.0:  # the ground falls away under the box's bottom: a fin, stop here
				b = minf(v + 1.0, brow[i] - 2.0)
				break
			v -= 1.0
		back[i] = b
	var k_reach: int = maxi(1, roundi(4.0 / plan.ds))
	plan.back_v.resize(n)
	for i: int in n:
		var m: float = INF
		for k: int in range(-k_reach, k_reach + 1):
			var j: int = posmod(i + k, n) if plan.closed else clampi(i + k, 0, n - 1)
			m = minf(m, back[j])
		plan.back_v[i] = m
	plan.brow_v = brow
	for sid: int in plan.seg_lo.size():  # each piece's back one straight line, as deep as it anywhere needs (#2484)
		var ia: int = plan.seg_i[sid]
		var ib: int = plan.seg_i[sid + 1] if sid + 1 < plan.seg_i.size() else n - 1
		var f: Vector3 = plan._fit(plan.back_v, ia, ib, RockCarvePlan.SEG_BACK_SLOPE)
		var shift: float = 0.0
		for i: int in range(ia, ib + 1):
			shift = maxf(shift, f.x + f.y * (plan.us[i] - plan.us[ia]) - plan.back_v[i])
		for i: int in range(ia, ib + 1):
			plan.back_v[i] = f.x + f.y * (plan.us[i] - plan.us[ia]) - shift


## The drape on a formation's cells: its profiles ([method drape_profile]).
static func drape(cs: Cells) -> void:
	var plan: RockCarvePlan = cs.plan
	drape_profile(plan)
	cs.brow_v = plan.brow_v
	cs.back_v = plan.back_v
	# The face's real top edge: the cells stand set back from the brow (by their own depth and tilt, often 10 m or
	# more), so the cap plates are measured from where the top cell's face actually is, the rearmost of it within a few
	# metres either side, so no plate starts out in front of the face.
	var n: int = plan.n_l
	var edge: PackedFloat32Array = PackedFloat32Array()
	edge.resize(n)
	for i: int in n:
		var u: float = plan.us[i]
		var y: float = plan.top_slab[i] - 0.3
		var ci: int = cell_at(cs, Vector2(u, y))
		edge[i] = plan.wall(u) + zfront(plan, cs.list[ci], Vector2(u, y)) if ci >= 0 else plan.brow_v[i]
	var k_reach: int = maxi(1, roundi(4.0 / plan.ds))
	plan.edge_v.resize(n)
	for i: int in n:
		var m: float = INF
		for k: int in range(-k_reach, k_reach + 1):
			var j: int = posmod(i + k, n) if plan.closed else clampi(i + k, 0, n - 1)
			m = minf(m, edge[j])
		plan.edge_v[i] = minf(m, plan.brow_v[i])


## Where a taller piece of the face stands over a lower one (#2484), its end recedes as it rises: a cell standing
## higher over the lower piece's top than its distance from the step over a per-step share (0.3 to 0.9, jittered per
## cell) is taken out, so the end steps back bed by bed instead of standing as one flat joint face.
static func _step_ends(plan: RockCarvePlan, work: _Work) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, &"step_ends"])
	var ns: int = plan.seg_lo.size()
	var share: PackedFloat32Array = PackedFloat32Array()
	share.resize(ns)
	for b: int in ns:
		share[b] = rng.randf_range(0.3, 0.9)
	plan.step_share = share
	for c: Cell in work.all():
		var bx: Vector4 = ConvexSolid.box(c.p)
		var sid: int = plan.seg_at(ConvexSolid.centroid(c.p).x)
		for side: int in [-1, 1]:
			var nb: int = sid + side
			if nb < 0 or nb >= ns:
				continue
			var b: int = sid if side < 0 else nb  # the step's index: the piece that starts there
			var ub: float = plan.seg_lo[b]
			var d: float = bx.x - ub if side < 0 else ub - bx.y
			var t_nb: float = plan.seg_top[nb].x + plan.seg_top[nb].y * (ub - plan.seg_lo[nb])
			var h: float = bx.z + plan.base_line(sid, ub) - t_nb
			if h > 0.0 and d < share[b] * h * rng.randf_range(0.7, 1.3):
				work.remove(c)
				break


## A step's exposed side (#2484): where a bed of piece `sid` at height `y` (over its base) ends at the face beside the
## step on `side` (-1 its start, 1 its end), and how its side recedes going back, so the side behind the face is not
## one flat wall but ledges at their own angles: (u where it ends at the face, how far it recedes per metre back, how
## far back the recession starts, 1 where the bed stands over the next piece's top, else 0).
static func step_side(plan: RockCarvePlan, sid: int, side: int, y: float) -> Vector4:
	var ns: int = plan.seg_lo.size()
	var nb: int = sid + side
	if sid < 0 or nb < 0 or nb >= ns or plan.step_share.is_empty():
		return Vector4.ZERO
	var b: int = sid if side < 0 else nb  # the step's index: the piece that starts there
	var ub: float = plan.seg_lo[b]
	var t_nb: float = plan.seg_top[nb].x + plan.seg_top[nb].y * (ub - plan.seg_lo[nb])
	var yw: float = y + plan.base_line(sid, ub)
	var h: float = yw - t_nb
	if h <= 0.0:
		return Vector4.ZERO
	# The angle and the start vary bed by bed: values on bands of STEP_BAND_M, eased between, so the cells of one bed
	# (and the plates on the top one) share nearly one line.
	var f: float = yw / STEP_BAND_M
	var k0: int = floori(f)
	var t: float = smoothstep(0.0, 1.0, f - k0)
	var vals: Array[Vector2] = []
	for k: int in [k0, k0 + 1]:
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = hash([plan.seed_value, &"step_side", b, k])
		vals.append(Vector2(rng.randf_range(STEP_RECEDE.x, STEP_RECEDE.y), rng.randf_range(0.0, STEP_START_M)))
	var kd: Vector2 = vals[0].lerp(vals[1], t)
	return Vector4(ub - side * plan.step_share[b] * h, kd.x * minf(1.0, 0.4 + h / 8.0), kd.y, 1.0)


## The slab between the foot's and the top's profiles, in convex pieces no wider than [constant PIECE_MAX_M].
static func _slab(plan: RockCarvePlan) -> Array[Cell]:
	if not plan.seg_lo.is_empty():  # draped (#2484): each piece on its own, its top its straight line
		var all: Array[Cell] = []
		var every_m: float = maxf(KNOT_M, plan.ds)
		for sid: int in plan.seg_lo.size():
			var ua: float = plan.seg_lo[sid]
			var ub: float = plan.seg_lo[sid + 1] if sid + 1 < plan.seg_lo.size() else plan.u_hi
			var ku2: PackedFloat32Array = PackedFloat32Array()
			var u: float = ua
			while u < ub - 0.5 * every_m:
				ku2.append(u)
				u += every_m
			ku2.append(ub)
			var kt2: PackedFloat32Array = PackedFloat32Array()
			var kb2: PackedFloat32Array = PackedFloat32Array()
			for x: float in ku2:
				kt2.append(maxf(plan.top_line(sid, x), plan.ip(x, plan.yq_u) + 1.0))
				kb2.append(plan.ip(x, plan.bot_slab))
			all.append_array(_pieces(ku2, kt2, kb2))
		return all
	var ku: PackedFloat32Array = PackedFloat32Array()
	var kt: PackedFloat32Array = PackedFloat32Array()
	var kb: PackedFloat32Array = PackedFloat32Array()
	var every: int = maxi(1, int(KNOT_M / plan.ds))
	for i: int in range(0, plan.n_l, every):
		ku.append(plan.us[i])
		kt.append(plan.top_slab[i])
		kb.append(plan.bot_slab[i])
	if ku[ku.size() - 1] != plan.us[plan.n_l - 1]:
		ku.append(plan.us[plan.n_l - 1])
		kt.append(plan.top_slab[plan.n_l - 1])
		kb.append(plan.bot_slab[plan.n_l - 1])
	if plan.closed:
		ku.append(plan.u_hi)
		kt.append(plan.top_slab[0])
		kb.append(plan.bot_slab[0])
	return _pieces(ku, kt, kb)


## The slab between knots' bottoms and tops in convex pieces no wider than [constant PIECE_MAX_M].
static func _pieces(ku: PackedFloat32Array, kt: PackedFloat32Array, kb: PackedFloat32Array) -> Array[Cell]:
	var turn: Callable = func(x: PackedFloat32Array, y: PackedFloat32Array, b: int) -> float:
		return (x[b] - x[b - 1]) * (y[b + 1] - y[b]) - (y[b] - y[b - 1]) * (x[b + 1] - x[b])
	var out: Array[Cell] = []
	var a: int = 0
	while a < ku.size() - 1:
		var b: int = a + 1
		while b + 1 < ku.size() and (turn.call(ku, kt, b) as float) <= 1.0e-9 and (turn.call(ku, kb, b) as float) >= -1.0e-9 \
				and ku[b + 1] - ku[a] < PIECE_MAX_M:
			b += 1
		var poly: PackedVector2Array = PackedVector2Array()
		for k: int in range(a, b + 1):
			poly.append(Vector2(ku[k], kb[k]))
		for k: int in range(b, a - 1, -1):
			poly.append(Vector2(ku[k], kt[k]))
		if ConvexSolid.area(poly) > 1.0:
			out.append(Cell.make(poly, 0.0, 0.0))
		a = b
	return out


## No deep undercut: the rim must not overhang a face set far back beneath it. Top down, twice, a cell sits at most a
## step behind any cell just above it that it shares much of its width with.
static func _no_deep_undercut(work: _Work) -> void:
	var cells: Array[Cell] = work.all()
	var boxes: Array[Vector4] = []
	for c: Cell in cells:
		boxes.append(ConvexSolid.box(c.p))
	var order: Array[int] = []
	for i: int in cells.size():
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return boxes[a].w > boxes[b].w or (boxes[a].w == boxes[b].w and a < b))
	# Cells by bucket of their u range, to find the ones above quickly.
	var span: float = work.widest
	var by_u: Dictionary = {}
	for i: int in cells.size():
		var key: int = floori(boxes[i].x / BUCKET_M)
		if not by_u.has(key):
			by_u[key] = PackedInt32Array()
		var l: PackedInt32Array = by_u[key] as PackedInt32Array
		l.append(i)
		by_u[key] = l
	for _pass: int in 2:
		for i: int in order:
			var bi: Vector4 = boxes[i]
			var lo_k: int = floori((bi.x - span) / BUCKET_M)
			var hi_k: int = floori(bi.y / BUCKET_M)
			var best: float = INF
			for key: int in range(lo_k, hi_k + 1):
				if not by_u.has(key):
					continue
				for k: int in by_u[key] as PackedInt32Array:
					if k == i:
						continue
					var bk: Vector4 = boxes[k]
					var ov: float = minf(bk.y, bi.y) - maxf(bk.x, bi.x)
					if ov > 0.3 * minf(bk.y - bk.x, bi.y - bi.x) and bk.z > 0.5 * (bi.z + bi.w) and bk.z < bi.w + 4.0:
						best = minf(best, cells[k].d)
			if best < INF:
				cells[i].d = minf(cells[i].d, best + 1.5)


# --- the blocks ---

## A face of a carved block: its points in the world, the same points in the formation's frame (u along the guide, y
## above the base, v out from the guide; the bedding frame the surface data is drawn in, M36.4), and whether it is a
## bevel.
class RockFace:
	extends RefCounted
	## Corners in the world, counter-clockwise seen from outside (about [member normal]).
	var world: PackedVector3Array = PackedVector3Array()
	## The same corners in the formation's frame: (u along, y up from the base, v out from the guide).
	var frame: PackedVector3Array = PackedVector3Array()
	var bevel: bool = false
	## Outward unit normal in the world.
	var normal: Vector3 = Vector3.ZERO
	## For a bevel (M36.4): each corner's place along the edge in metres and across it, 0 at the face the bevel was cut
	## from and 1 at the face beyond. Measured in the block's straight frame from the planes of those two faces, so it
	## runs on unbroken through the strips and fan pieces of one edge.
	var bevel_uv: PackedVector2Array = PackedVector2Array()


## The faces one cell became.
class Block:
	extends RefCounted
	var cell: int = 0
	## u of the cell's middle.
	var u: float = 0.0
	var faces: Array[RockFace] = []


## Cells whose (u, y) box covers a 2 m square, for finding the cell under a point.
static func _grid(cs: Cells) -> Dictionary:
	if cs.has_meta(&"grid"):
		return cs.get_meta(&"grid") as Dictionary
	var g: Dictionary = {}
	for ci: int in cs.list.size():
		var b: Vector4 = ConvexSolid.box(cs.list[ci].p)
		for gx: int in range(floori(b.x / 2.0), floori(b.y / 2.0) + 1):
			for gy: int in range(floori(b.z / 2.0), floori(b.w / 2.0) + 1):
				var key: Vector2i = Vector2i(gx, gy)
				if not g.has(key):
					g[key] = PackedInt32Array()
				var l: PackedInt32Array = g[key] as PackedInt32Array
				l.append(ci)
				g[key] = l
	cs.set_meta(&"grid", g)
	return g


## The index of the cell under (u, y), or -1.
static func cell_at(cs: Cells, x: Vector2) -> int:
	var g: Dictionary = _grid(cs)
	var q: Vector2 = x
	if cs.plan.closed:
		q.x = cs.plan.u_lo + fposmod(q.x - cs.plan.u_lo, cs.plan.length_m)
	var key: Vector2i = Vector2i(floori(q.x / 2.0), floori(q.y / 2.0))
	if not g.has(key):
		return -1
	for ci: int in g[key] as PackedInt32Array:
		if ConvexSolid.contains(cs.list[ci].p, q):
			return ci
	return -1


## Where a cell's face stands at (u, y), out from the wall's line: negative is set back.
static func zfront(plan: RockCarvePlan, c: Cell, x: Vector2) -> float:
	return -plan.tanb * (x.y - plan.foot) - c.d + c.tu * (x.x - c.m.x) + c.ty * (x.y - c.m.y)


## How far each edge of cell `ci` stands proud of what lies across it (INF with nothing there), and how far back its
## sides can show (to its deepest neighbour, with room for the bend): [PackedFloat32Array per edge, reach].
static func proud(cs: Cells, ci: int) -> Array:
	var plan: RockCarvePlan = cs.plan
	var c: Cell = cs.list[ci]
	var p: PackedVector2Array = c.p
	var m: int = p.size()
	var pr: PackedFloat32Array = PackedFloat32Array()
	pr.resize(m)
	pr.fill(INF)
	var reach: float = 3.0
	var sid: int = plan.seg_at(c.m.x)
	for i: int in m:
		var e: Vector2 = p[(i + 1) % m] - p[i]
		var nrm: Vector2 = Vector2(e.y, -e.x) / (e.length() + 1.0e-12)
		for f: float in [0.2, 0.5, 0.8]:
			var x: Vector2 = p[i] + e * f + nrm * 0.15
			var sx: int = plan.seg_at(x.x)
			if sx != sid:  # across a step between pieces (#2484): what lies there at the same world height
				x.y += plan.base_line(sid, x.x) - plan.base_line(sx, x.x)
			var k: int = cell_at(cs, x)
			if k < 0:
				pr[i] = minf(pr[i], 1.0e9)
				reach = maxf(reach, 1.0e9)
				continue
			var d: float = zfront(plan, c, x) - zfront(plan, cs.list[k], x)
			pr[i] = minf(pr[i], d)
			reach = maxf(reach, d + 2.5)
	return [pr, reach]


## Each cell's run back ([member Cells.runs]), worked down the face from the top: a block's top stays level under what
## lies on it, and falls at the run slope behind where that ends (the deepest of the blocks on it), or behind its own
## face with nothing on it (#2462). A block above ends where it runs back to, or where its falling top meets its bottom.
static func runs(cs: Cells) -> void:
	var plan: RockCarvePlan = cs.plan
	var n: int = cs.list.size()
	cs.runs.resize(n)
	var tops: Array = []
	for ci: int in n:
		tops.append([ConvexSolid.box(cs.list[ci].p).w, ci])
	tops.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	var done: PackedByteArray = PackedByteArray()
	done.resize(n)
	var tn: float = tan(deg_to_rad(plan.style.run_slope_deg))
	for t: Array in tops:
		var ci: int = t[1]
		var c: Cell = cs.list[ci]
		var p: PackedVector2Array = c.p
		var m: int = p.size()
		var v_fall: float = INF
		var ytop: float = float(t[0])
		var v_top: float = INF  # its face at its top (the rearmost of it)
		for k: int in m:
			if p[k].y >= ytop - 0.5:
				v_top = minf(v_top, plan.wall(c.m.x) + zfront(plan, c, p[k]))
			var e: Vector2 = p[(k + 1) % m] - p[k]
			if e.x > -0.3 * e.length():  # not an upper edge (the polygon winds counter-clockwise)
				continue
			var nrm: Vector2 = Vector2(e.y, -e.x) / (e.length() + 1.0e-12)
			for f: float in [0.2, 0.5, 0.8]:
				var o: int = cell_at(cs, p[k] + e * f + nrm * 0.15)
				if o < 0 or o == ci or done[o] == 0 or plan.w_end(cs.list[o].m.x) < 0.25:
					continue
				var ro: Vector4 = cs.runs[o]
				var back: float = ro.x - ro.y
				if tn > 0.0:
					var bo: Vector4 = ConvexSolid.box(cs.list[o].p)
					back = maxf(back, ro.w - (bo.w - bo.z) / tn)
				v_fall = minf(v_fall, back - 1.0)
		if not is_finite(v_fall):
			v_fall = v_top
		cs.runs[ci] = _run(cs, ci, v_fall)
		done[ci] = 1


## How cell `ci`'s block runs back, its top falling from [param v_fall]: (v of its face, how far back it runs, 1 where a
## limit cut it short, v_fall).
static func _run(cs: Cells, ci: int, v_fall: float) -> Vector4:
	var plan: RockCarvePlan = cs.plan
	var q: RockCarveStyle = plan.style
	var c: Cell = cs.list[ci]
	var p: PackedVector2Array = c.p
	var m: Vector2 = c.m
	var reach: float = proud(cs, ci)[1] as float
	var l_back: float = minf(q.deep, reach)
	var umin: float = INF
	var umax: float = -INF
	for x: Vector2 in p:
		var xb: Vector2 = cs.bend(x)
		umin = minf(umin, xb.x)
		umax = maxf(umax, xb.x)
	var i0: int = clampi(roundi((umin - plan.u_lo) / plan.ds), 0, plan.n_l - 1)
	var i1: int = clampi(roundi((umax - plan.u_lo) / plan.ds), 0, plan.n_l - 1)
	var cmax: float = -INF
	var top_min: float = INF
	var rb: float = INF
	var trim: bool = false
	for i: int in range(i0, i1 + 1):
		cmax = maxf(cmax, plan.curv[i])
		top_min = minf(top_min, plan.top_u[i])
		rb = minf(rb, plan.room_b[i])
		trim = trim or plan.opp_near[i] == 1
	var short: bool = false
	var y_ref: float = minf(ConvexSolid.box(p).w, top_min) - 1.0
	var vface: float = plan.wall(m.x) + zfront(plan, c, m)
	# Run the block back into the hill: on the generator's slopes the ground behind a block high on the face comes up to
	# its top only well behind it, and a block stopped short stands in front of the hill with water behind it (#2462).
	# Where the ground behind comes up to the block's top within HILL_REACH_M at every sample it spans, the block runs
	# back to there (past the style's depth: that bounds how far its sides show, not how far the hill lies).
	var v_hill: float = INF
	if not cs.back_v.is_empty():  # draped (#2484): back to the box's back, wherever the land puts it
		var vbk: float = INF
		for i: int in range(i0, i1 + 1):
			vbk = minf(vbk, cs.back_v[i])
		l_back = maxf(2.0, vface - vbk)
		v_hill = -INF
		i1 = i0 - 1  # no hill search
	for i: int in range(i0, i1 + 1):
		var vh: float = _hill_behind(plan, i, vface, y_ref, v_fall)
		if not is_finite(vh):
			v_hill = -INF
			break
		v_hill = minf(v_hill, vh)
	if not cs.back_v.is_empty():
		pass
	elif is_finite(v_hill):
		# As deep as reaching the hill takes, and as its sides show; a block whose sides could show without end (nothing
		# beside it) needs no more than the hill (the style's depth would run it on past the hill's edge).
		var sides: float = reach if reach < q.deep else 4.0
		l_back = maxf(sides, vface - v_hill + HILL_PAST_M)
	else:
		var vb: float = -INF
		for i: int in range(i0, i1 + 1):
			for k: int in range(plan.j0, -1, -1):
				var v: float = plan.v_of(k)
				if plan.ground_at(i, k) < y_ref and v < vface - 1.0:
					vb = maxf(vb, v)
					break
		if vb > -INF:  # the ground behind does not come up to it: stop the block where it falls below it
			var lg: float = maxf(4.0, vface - vb + 1.0)
			short = short or lg < l_back
			l_back = minf(l_back, lg)
	if is_finite(rb) and not trim:  # half the room behind, less a margin, so the far side's blocks fit too
		var lr: float = maxf(2.0, 0.45 * rb + vface)
		short = short or lr < l_back
		l_back = minf(l_back, lr)
	if cmax > 1.0e-4 and not trim:  # round a bend the lines going back close on each other: stop well short
		var lb: float = maxf(2.0, 0.7 * (vface + 1.0 / cmax))
		short = short or lb < l_back
		l_back = minf(l_back, lb)
	return Vector4(vface, l_back, 1.0 if short else 0.0, v_fall)


## The blocks of the cells whose middle lies in [u0, u1) (all of them by default).
static func blocks(cs: Cells, u0: float = -INF, u1: float = INF) -> Array[Block]:
	var out: Array[Block] = []
	for ci: int in cs.list.size():
		var u: float = cs.list[ci].m.x
		if u < u0 or u >= u1:
			continue
		var b: Block = block(cs, ci)
		if b != null:
			out.append(b)
	for pl: RockPlates.Plate in cs.plates:  # the draped box's cap (#2484)
		if pl.u < u0 or pl.u >= u1:
			continue
		var pb: Block = RockPlates.block(cs.plan, pl)
		if pb != null:
			out.append(pb)
	return out


## Cell `ci` as a block, or null where the rock has faded out.
static func block(cs: Cells, ci: int) -> Block:
	var plan: RockCarvePlan = cs.plan
	var q: RockCarveStyle = plan.style
	var c: Cell = cs.list[ci]
	var m: Vector2 = c.m
	if plan.w_end(m.x) < 0.25:
		return null
	var sid: int = plan.seg_at(m.x)  # its piece's own base (#2484)
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = hash([plan.seed_value, &"block", ci])
	var p: PackedVector2Array = c.p
	var n0: int = p.size()
	var span: float = sqrt(ConvexSolid.area(p))
	var wm: float = cs.w(&"M", m.x, m.y)
	var we: float = cs.w(&"E", m.x, m.y)
	var bw: float = minf(maxf(c.bev, r.randf_range(q.bevel.x, q.bevel.y)) + 0.45 * q.round * we, span * 0.2)
	var pr_reach: Array = proud(cs, ci)
	var pr: PackedFloat32Array = pr_reach[0] as PackedFloat32Array
	var reach: float = pr_reach[1] as float
	# Edges wholly hidden by a neighbour reach on under it.
	var nrm0: Array[Vector2] = []
	var pe: PackedVector2Array = PackedVector2Array([Vector2(-1.0e4, -1.0e4), Vector2(1.0e4, -1.0e4),
			Vector2(1.0e4, 1.0e4), Vector2(-1.0e4, 1.0e4)])
	for i: int in n0:
		var e: Vector2 = p[(i + 1) % n0] - p[i]
		var nrm: Vector2 = Vector2(e.y, -e.x) / (e.length() + 1.0e-12)
		nrm0.append(nrm)
		pe = ConvexSolid.split(pe, nrm, p[i].dot(nrm) + (bw + 0.12 if pr[i] < 0.03 else 0.0))[0]
	pe = ConvexSolid.ccw(pe)
	var ne: int = pe.size()
	var src: PackedInt32Array = PackedInt32Array()
	for j: int in ne:
		var e: Vector2 = pe[(j + 1) % ne] - pe[j]
		var nj: Vector2 = Vector2(e.y, -e.x) / (e.length() + 1.0e-12)
		var best: int = 0
		for i: int in n0:
			if nj.dot(nrm0[i]) > nj.dot(nrm0[best]):
				best = i
		src.append(best)
	var bwe: PackedFloat32Array = PackedFloat32Array()
	for i: int in n0:
		bwe.append(bw * r.randf_range(0.7, 1.3))
	# Subdivide, then bend.
	var pts: PackedVector2Array = PackedVector2Array()
	var of: PackedInt32Array = PackedInt32Array()
	var corner: PackedByteArray = PackedByteArray()
	for j: int in ne:
		var a: Vector2 = pe[j]
		var b: Vector2 = pe[(j + 1) % ne]
		var pieces: int = maxi(1, ceili(a.distance_to(b) / 1.8))
		for t: int in pieces:
			pts.append(cs.bend(a + (b - a) * float(t) / pieces))
			of.append(src[j])
			corner.append(1 if t == 0 else 0)
	var n: int = pts.size()
	if n < 3 or ConvexSolid.signed_area(pts) <= 0.0:
		return null
	var cen: Vector2 = ConvexSolid.centroid(pts)
	var z0: float = zfront(plan, c, m)
	var run: Vector4 = cs.runs[ci]
	var vface: float = run.x
	var l_back: float = run.y
	var short: bool = run.z > 0.5
	var umin: float = INF
	var umax: float = -INF
	for x: Vector2 in pts:
		umin = minf(umin, x.x)
		umax = maxf(umax, x.x)
	var kap: float = 0.0
	for i: int in range(clampi(roundi((umin - plan.u_lo) / plan.ds), 0, plan.n_l - 1),
			clampi(roundi((umax - plan.u_lo) / plan.ds), 0, plan.n_l - 1) + 1):
		kap = maxf(kap, absf(plan.curv[i]))
	# A face is carried to the world by its corners, so across a bend it is a chord: how wide a strip stays within a
	# quarter unit of the curve, as deep as the block runs back.
	var du_bend: float = maxf(1.5, sqrt(2.0 / (1.0 / kap + maxf(30.0, l_back))) / kap) if kap > 1.0e-4 else 1.0e9
	var zc: Callable = func(x: Vector2) -> float: return zfront(plan, c, x)
	# Chips come off what stands proud: corners first, then edges.
	var cs_pts: PackedVector2Array = PackedVector2Array()
	var es_pts: PackedVector2Array = PackedVector2Array()
	for i: int in n:
		if corner[i] == 1 and pr[of[i]] > 0.25 and pr[of[posmod(i - 1, n)]] > 0.25:
			cs_pts.append(pts[i])
		elif corner[i] == 0 and pr[of[i]] > 0.25:
			es_pts.append(pts[i])
	var targets: Array[Vector3] = []  # x, y, size
	if not cs_pts.is_empty() and r.randf() < q.chip * wm:
		var x: Vector2 = cs_pts[r.randi_range(0, cs_pts.size() - 1)]
		targets.append(Vector3(x.x, x.y, r.randf_range(q.chip_size.x, q.chip_size.y)))
	if not es_pts.is_empty() and r.randf() < 0.5 * q.chip * wm:
		var x: Vector2 = es_pts[r.randi_range(0, es_pts.size() - 1)]
		targets.append(Vector3(x.x, x.y, r.randf_range(q.chip_size.x, q.chip_size.y) * 0.6))
	if q.round * we > 0.5:
		for x: Vector2 in cs_pts:
			targets.append(Vector3(x.x, x.y, r.randf_range(0.25, 0.7)))
	var chips: Array[Vector4] = []  # normal, offset
	for t: Vector3 in targets:
		var x: Vector2 = Vector2(t.x, t.y)
		var o: Vector2 = (x - cen).normalized() * r.randf_range(0.5, 1.0)
		var cn: Vector3 = Vector3(o.x + r.randfn(0.0, 0.15), o.y + r.randfn(0.0, 0.15), r.randf_range(0.5, 1.1)).normalized()
		var xq: Vector3 = Vector3(x.x - m.x, x.y - m.y, (zc.call(x) as float) - z0)
		chips.append(Vector4(cn.x, cn.y, cn.z, xq.dot(cn) - t.z * minf(1.0, span / 6.0)))
	# Behind where what lies on it ends (its face, with nothing on it) its top falls going back at the run slope, so what
	# runs back sinks into its own bottom and the ground behind instead of standing out as a long straight beam (#2462).
	var slope_cut: Vector4 = Vector4.ZERO
	var tn: float = tan(deg_to_rad(q.run_slope_deg))
	if tn > 0.0 and cs.brow_v.is_empty():
		var ytop: float = -INF
		for x: Vector2 in pts:
			ytop = maxf(ytop, x.y)
		var sn: Vector3 = Vector3(0.0, 1.0, -tn).normalized()
		slope_cut = Vector4(sn.x, sn.y, sn.z, sn.dot(Vector3(0.0, ytop - m.y, run.w - vface)))
	# Beside a step, its side recedes going back (#2484): a vertical cut leaning back from where its bed ends.
	var side_cuts: Array[Vector4] = []
	if sid >= 0 and not plan.step_share.is_empty():
		var bxc: Vector4 = ConvexSolid.box(p)
		for side: int in [-1, 1]:
			var ss: Vector4 = step_side(plan, sid, side, m.y)
			if ss.w < 0.5 or side * (ss.x - (bxc.y if side > 0 else bxc.x)) > ss.y * maxf(l_back - ss.z, 0.0):
				continue
			# Keep side·(u − end) ≤ −k·(depth − start), depth = −z.
			var cn: Vector3 = Vector3(float(side), 0.0, -ss.y)
			var cl: float = cn.length()
			side_cuts.append(Vector4(cn.x / cl, 0.0, cn.z / cl, (side * (ss.x - m.x) + ss.y * ss.z) / cl))
	var blk: Block = Block.new()
	blk.cell = ci
	blk.u = m.x
	# Convex pieces: fans from the middle, each as wide as stays convex.
	var i: int = 0
	while i < n:
		var j: int = i + 1
		while j < n and j - i < n - 1 and ConvexSolid.is_convex(_fan(cen, pts, i, j + 1)):
			j += 1
		var idx: PackedInt32Array = PackedInt32Array()
		for k: int in range(i, j + 1):
			idx.append(k % n)
		i = j
		var poly: PackedVector2Array = PackedVector2Array([cen])
		for k: int in idx:
			poly.append(pts[k])
		var nn: int = poly.size()
		var qf: PackedVector3Array = PackedVector3Array()
		var qb: PackedVector3Array = PackedVector3Array()
		for x: Vector2 in poly:
			qf.append(Vector3(x.x - m.x, x.y - m.y, (zc.call(x) as float) - z0))
			qb.append(Vector3(x.x - m.x, x.y - m.y, -l_back))
		var fn: Vector3 = (qf[1] - qf[0]).cross(qf[2] - qf[0]).normalized()
		var back: PackedVector3Array = qb.duplicate()
		back.reverse()
		var f: Array[ConvexSolid.Face] = [ConvexSolid.Face.make(qf, fn), ConvexSolid.Face.make(back, Vector3(0, 0, -1))]
		var wn: Array[Vector3] = []
		for a: int in nn:
			var b: int = (a + 1) % nn
			var e: Vector2 = poly[b] - poly[a]
			var w: Vector3 = Vector3(e.y, -e.x, 0.0) / (e.length() + 1.0e-12)
			wn.append(w)
			f.append(ConvexSolid.Face.make(PackedVector3Array([qf[a], qb[a], qb[b], qf[b]]), w))
		var inner: Array[Vector4] = [Vector4(wn[0].x, wn[0].y, wn[0].z, qf[0].dot(wn[0])),
				Vector4(wn[nn - 1].x, wn[nn - 1].y, wn[nn - 1].z, qf[0].dot(wn[nn - 1]))]
		if slope_cut != Vector4.ZERO:
			var gs: Array[ConvexSolid.Face] = ConvexSolid.clip(f, Vector3(slope_cut.x, slope_cut.y, slope_cut.z),
					slope_cut.w)
			if gs.size() < 4:
				continue
			f = gs
		var gone: bool = false
		for sc: Vector4 in side_cuts:
			var gs: Array[ConvexSolid.Face] = ConvexSolid.clip(f, Vector3(sc.x, sc.y, sc.z), sc.w)
			if gs.size() < 4:
				gone = true
				break
			f = gs
		if gone:
			continue
		for ch: Vector4 in chips:
			var g: Array[ConvexSolid.Face] = ConvexSolid.clip(f, Vector3(ch.x, ch.y, ch.z), ch.w)
			if g.size() >= 4:
				f = g
		if f.size() < 4:
			continue
		# Bevel the rim where the edge shows; the next piece's first edge too, so the two pieces meet without a gap.
		var ks: PackedInt32Array = PackedInt32Array([posmod(idx[0] - 1, n)])
		for k: int in range(0, idx.size() - 1):
			if not ks.has(idx[k]):
				ks.append(idx[k])
		if not ks.has(idx[idx.size() - 1]):
			ks.append(idx[idx.size() - 1])
		for k: int in ks:
			var o: int = of[k]
			if pr[o] < 0.03:
				continue
			var e: Vector2 = pts[(k + 1) % n] - pts[k]
			var w: Vector3 = Vector3(e.y, -e.x, 0.0) / (e.length() + 1.0e-12)
			var bn: Vector3 = (fn + w).normalized()
			var qk: Vector3 = Vector3(pts[k].x - m.x, pts[k].y - m.y, (zc.call(pts[k]) as float) - z0)
			var g: Array[ConvexSolid.Face] = ConvexSolid.clip(f, bn, qk.dot(bn) - bwe[o] * 0.6, true,
					_plane(fn, qf[0]), _plane(w, qk))
			if g.size() >= 4:
				f = g
		# And the upright corners between two edges that show.
		for a: int in range(2, nn - 1):
			var k: int = idx[a - 1]
			if corner[k] == 1 and pr[of[k]] >= 0.03 and pr[of[posmod(k - 1, n)]] >= 0.03 and wn[a - 1].dot(wn[a]) < 0.9:
				var bn: Vector3 = (wn[a - 1] + wn[a]).normalized()
				var g: Array[ConvexSolid.Face] = ConvexSolid.clip(f, bn, qf[a].dot(bn) - bw * 0.45, true,
						_plane(wn[a - 1], qf[a]), _plane(wn[a], qf[a]))
				if g.size() >= 4:
					f = g
		for face: ConvexSolid.Face in f:
			var a3: PackedVector3Array = face.pts
			if a3.size() < 3:
				continue
			var deep_back: bool = true
			for x: Vector3 in a3:
				deep_back = deep_back and x.z < -l_back + 1.0
			if deep_back and not short:
				continue
			var between: bool = false
			for pl: Vector4 in inner:
				var pn: Vector3 = Vector3(pl.x, pl.y, pl.z)
				if absf(face.n.dot(pn)) > 0.9999:
					var on: bool = true
					for x: Vector3 in a3:
						on = on and absf(x.dot(pn) - pl.w) < 1.0e-6
					between = between or on
			if between:
				continue
			# A bevel's own axes: along its edge (the line where the two faces it runs between would meet), and across
			# it by how deep a point lies under each of them: on the bevel's plane the two depths sum to its width, so
			# every piece and strip of one bevel shares one scale.
			var along: Vector3 = Vector3.ZERO
			var pa: Vector4 = face.from_plane
			var pb: Vector4 = face.to_plane
			if face.bevel and pa != Vector4.ZERO and pb != Vector4.ZERO:
				along = Vector3(pa.x, pa.y, pa.z).cross(Vector3(pb.x, pb.y, pb.z)).normalized()
			var off: Vector3 = Vector3(m.x, m.y, z0)
			var parts: Array[PackedVector3Array] = strips(a3, du_bend)
			if not plan.brow_v.is_empty():  # draped: fold each strip at the brow, and every few metres behind it
				parts = _folds(parts, plan.ip(m.x, plan.brow_v) - plan.wall(m.x) - z0)
			for st: PackedVector3Array in parts:
				var rf: RockFace = RockFace.new()
				rf.bevel = face.bevel
				for x: Vector3 in st:
					rf.frame.append(_to_frame(plan, x, m, z0))
					rf.world.append(_to_world(plan, x, m, z0, sid))
					if along != Vector3.ZERO:
						var da: float = maxf(pa.w - Vector3(pa.x, pa.y, pa.z).dot(x), 0.0)
						var db: float = maxf(pb.w - Vector3(pb.x, pb.y, pb.z).dot(x), 0.0)
						rf.bevel_uv.append(Vector2((x + off).dot(along), clampf(da / maxf(da + db, 1.0e-6), 0.0, 1.0)))
				_orient(plan, rf, st, face.n, m, z0, sid)
				blk.faces.append(rf)
	return blk


## The plane with normal `n` through `p`, as (n, offset).
static func _plane(n: Vector3, p: Vector3) -> Vector4:
	return Vector4(n.x, n.y, n.z, n.dot(p))


## A point of a block's straight frame (x along, y up, z out, about the cell's middle `m` and face `z0`) in the
## formation's frame and in the world.
static func _to_frame(plan: RockCarvePlan, x: Vector3, m: Vector2, z0: float) -> Vector3:
	var u: float = x.x + m.x
	return Vector3(u, x.y + m.y, plan.wall(u) + x.z + z0)


static func _to_world(plan: RockCarvePlan, x: Vector3, m: Vector2, z0: float, sid: int = -1) -> Vector3:
	var f: Vector3 = _to_frame(plan, x, m, z0)
	return plan.world(f.x, f.y - drop(plan, f.x, f.z), f.z, sid)


## Gives a face its world normal (Newell's, turned to agree with `n`, the outward normal in the straight frame, carried
## to the world) and winds its corners counter-clockwise about it.
static func _orient(plan: RockCarvePlan, rf: RockFace, st: PackedVector3Array, n: Vector3, m: Vector2, z0: float,
		sid: int = -1) -> void:
	var w: PackedVector3Array = rf.world
	var k: int = w.size()
	var nn: Vector3 = Vector3.ZERO
	var c: Vector3 = Vector3.ZERO
	for i: int in k:
		var a: Vector3 = w[i]
		var b: Vector3 = w[(i + 1) % k]
		nn += Vector3((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y))
	for x: Vector3 in st:
		c += x
	c /= k
	var out: Vector3 = _to_world(plan, c + n * 0.05, m, z0, sid) - _to_world(plan, c, m, z0, sid)
	if nn.length_squared() < 1.0e-18:
		rf.normal = out.normalized()
		return
	nn = nn.normalized()
	if nn.dot(out) < 0.0:
		rf.world.reverse()
		rf.frame.reverse()
		rf.bevel_uv.reverse()
	rf.normal = nn if nn.dot(out) >= 0.0 else -nn


## The fan from `cen` through pts[i..j] (indices wrapping).
static func _fan(cen: Vector2, pts: PackedVector2Array, i: int, j: int) -> PackedVector2Array:
	var poly: PackedVector2Array = PackedVector2Array([cen])
	for k: int in range(i, j + 1):
		poly.append(pts[k % pts.size()])
	return poly


## A face (x along the wall) cut into strips no wider than `du` along x.
static func strips(a: PackedVector3Array, du: float) -> Array[PackedVector3Array]:
	var x0: float = INF
	var x1: float = -INF
	for q: Vector3 in a:
		x0 = minf(x0, q.x)
		x1 = maxf(x1, q.x)
	if x1 - x0 <= du:
		return [a]
	var count: int = ceili((x1 - x0) / du)
	var out: Array[PackedVector3Array] = []
	for k: int in count:
		var q: PackedVector3Array = a
		if k > 0:
			q = _half(q, x0 + (x1 - x0) * k / count, -1.0)
		if q.size() >= 3 and k < count - 1:
			q = _half(q, x0 + (x1 - x0) * (k + 1) / count, 1.0)
		if q.size() >= 3:
			out.append(q)
	return out


## Strips cut where the drape folds them (#2484): at the brow, local z = [param zb], so each side maps flat.
static func _folds(parts: Array[PackedVector3Array], zb: float) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	for a: PackedVector3Array in parts:
		var z0: float = INF
		var z1: float = -INF
		for q: Vector3 in a:
			z0 = minf(z0, q.z)
			z1 = maxf(z1, q.z)
		if z0 >= zb - 0.05 or z1 <= zb + 0.05:
			out.append(a)
			continue
		var sw: PackedVector3Array = PackedVector3Array()
		for q: Vector3 in a:
			sw.append(Vector3(q.z, q.y, q.x))
		for sg: float in [-1.0, 1.0]:
			var h: PackedVector3Array = _half(sw, zb, sg)
			if h.size() >= 3:
				var back: PackedVector3Array = PackedVector3Array()
				for q: Vector3 in h:
					back.append(Vector3(q.z, q.y, q.x))
				out.append(back)
	return out


## The part of a polygon with sg * (x - h) <= 0.
static func _half(q: PackedVector3Array, h: float, sg: float) -> PackedVector3Array:
	var r: PackedVector3Array = PackedVector3Array()
	var m: int = q.size()
	for i: int in m:
		var p0: Vector3 = q[i]
		var p1: Vector3 = q[(i + 1) % m]
		var d0: float = sg * (p0.x - h)
		var d1: float = sg * (p1.x - h)
		if d0 <= 1.0e-9:
			r.append(p0)
		if (d0 < -1.0e-9 and d1 > 1.0e-9) or (d0 > 1.0e-9 and d1 < -1.0e-9):
			r.append(p0 + (p1 - p0) * (d0 / (d0 - d1)))
	return r if r.size() >= 3 else PackedVector3Array()


## Where, going back from [param vface] at sample [param i], the ground first comes up to [param y] (above the base)
## fallen at the run slope behind [param v_fall] (where the block's top falls, [method runs]), or to within
## [constant HILL_DIP_M] of it (a brow just short of the top still holds the block's back; looking on past it for ground
## the full height ran a thin top block far out across the plateau behind, #2462): its v, or -INF when it does not
## within [constant HILL_REACH_M], or dips on the way (more than [constant HILL_DIP_M] below the highest it has come up
## to): a block run back over a dip would bridge it, hanging in the water. On the plan's own samples, then on the ground
## grid past them.
static func _hill_behind(plan: RockCarvePlan, i: int, vface: float, y: float, v_fall: float = INF) -> float:
	var stop: float = vface - HILL_REACH_M
	var g_max: float = -INF
	for k: int in range(plan.j0, -1, -1):
		var v: float = plan.v_of(k)
		if v < stop:
			return -INF
		if v >= vface - 1.0:
			continue
		var g: float = plan.ground_at(i, k)
		if g >= y - HILL_DIP_M - run_drop(plan, v_fall - v):
			return v
		g_max = maxf(g_max, g)
		if g < g_max - HILL_DIP_M:
			return -INF
	var v: float = minf(plan.v_lo, vface - 1.0) - 2.0
	while v >= stop:
		var g: float = plan.nat(plan.us[i], v)
		if g >= y - HILL_DIP_M - run_drop(plan, v_fall - v):
			return v
		g_max = maxf(g_max, g)
		if g < g_max - HILL_DIP_M:
			return -INF
		v -= 2.0
	return -INF


## How far a block's top has fallen [param back] metres behind where it starts falling, at the style's run slope.
static func run_drop(plan: RockCarvePlan, back: float) -> float:
	return tan(deg_to_rad(plan.style.run_slope_deg)) * maxf(back, 0.0)
