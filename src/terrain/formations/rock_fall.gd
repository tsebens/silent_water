class_name RockFall
extends RefCounted
## Fallen rock at the foot of a carved formation (M36.6, #2414): the prototype's `rockfall`
## (`tools/cliff_spike/cliff4.py`, #2302), with the same sizing law, settled without physics.
##
## More rock lies where more broke away above, and a taller face sheds larger blocks: a rock's size is
## `unit * (1 + k)`, k drawn from a negative binomial with shape `r` and `p = h0 / (h0 + height ^ power)`, where height
## is the face above that spot; the volume shed and how far out it runs grow with that height. Each rock is dropped onto
## a pile height grid, largest first, so the small ones fill in round the big ones; a rock that would land too high up
## the pile is left out. The prototype keyed its pile by (u, distance out) and clamped the far rows together, then let
## physics settle the rocks; here the pile is a world grid, so a rock rests on what lies under it. The rocks are the
## decoration's boulders and cobbles.
##
## Deterministic from the formation's sub-seed; run once per formation (the pile is shared along it), then each stretch
## shows the rocks whose u lies in it.

## The smallest rock (m).
const UNIT_M: float = 0.35
## Detritus on the cap's plates (#2470): the same law, keyed to the plates' size (the cap's slab size, rim_w) in place
## of the face's height, with a much smaller spread: the smallest rock, the share of the slab size that stands for
## height, and the largest as a share of it; how many rocks per metre of capped rim, the share of those in clumps, how
## far back from the rim they lie (an exponential, as a share of the slab size), and the most per formation.
const TOP_UNIT_M: float = 0.2
const TOP_SCALE: float = 0.15
const TOP_BIGGEST: float = 0.04
const TOP_PER_M: float = 0.25
const TOP_CLUMP: float = 0.5
const TOP_BACK: float = 0.3
const TOP_MOST: int = 600
## The negative binomial's shape: higher pushes the whole spread towards larger rocks.
const R: float = 0.8
## p = H0 / (H0 + height ^ POWER): the mean of k is R * height ^ POWER / H0.
const H0: float = 2.0
## 1 makes rock size grow in step with height; lower holds the big faces back.
const POWER: float = 0.65
## No rock larger than this share of the face's height.
const BIGGEST: float = 0.15
## Rock at the foot, m^3 per metre of face per m^2 of height (a face twice as tall sheds four times as much).
const VOLUME: float = 0.017
## How far out the pile runs, as a share of the height.
const REACH: float = 0.11
## At most this many rocks per formation.
const MOST: int = 2600
## Rocks under this size are cobbles, the rest boulders.
const COBBLE_M: float = 1.0
## Only a face at least this tall sheds rock, and only where at least this share of the rock stands.
const MIN_DROP_M: float = 6.0
const MIN_W_END: float = 0.35
## How far above its foot the front is read, for where the pile starts.
const FRONT_BAND_M: float = 4.0
## The pile grid's step (world x and z).
const PILE_STEP_M: float = 0.5
## A rock rests on this share of the pile under its footprint (the rest of it settles in among the rocks there), and
## raises the pile in a dome as wide as the rock, this share of its size high above where it rests.
const PILE_REST: float = 0.6
const PILE_TOP: float = 0.8
## A rock rolls down the pile while the slope under it is steeper than this (talus rests at about 35 degrees), at most
## this many cells.
const REPOSE: float = 0.7
const ROLL_MOST: int = 24
## Half the footprint's side, and of its middle, as a share of the rock's size.
const FOOTPRINT: float = 0.4
const CORE: float = 0.15
## How far into the ground a rock is sunk, as a share of its size.
const SINK: float = 0.15

## One fallen rock: where its bottom rests (world), its size (m, its largest extent), its turn (yaw then a small tilt),
## boulder or cobble, and a draw for which of its entry's shapes (taken modulo the entry's count).
class Rock:
	extends RefCounted
	var u: float = 0.0
	var rest: Vector3 = Vector3.ZERO
	var size: float = 1.0
	var basis: Basis = Basis.IDENTITY
	var cobble: bool = false
	var variant: int = 0


## What the rockfall reads of the carve, per u sample: the front near the foot (v, NAN where no rock stands there) and
## how far the face was set back on average (the prototype's `vfront` and `lost`).
class Face:
	extends RefCounted
	var vfront: PackedFloat32Array = PackedFloat32Array()
	var lost: PackedFloat32Array = PackedFloat32Array()


static func face(cs: RockCarve.Cells) -> Face:
	var plan: RockCarvePlan = cs.plan
	var f: Face = Face.new()
	f.vfront.resize(plan.n_l)
	f.lost.resize(plan.n_l)
	for i: int in plan.n_l:
		var u: float = plan.us[i]
		var wall: float = plan.wall(u)
		var best: float = -INF
		var lost: float = 0.0
		var n: int = 0
		var y: float = plan.y0
		while y <= plan.top_max + 1.0e-6:
			var x: Vector2 = Vector2(u, y)
			var ci: int = RockCarve.cell_at(cs, x)
			if ci >= 0:
				var c: RockCarve.Cell = cs.list[ci]
				var z: float = -plan.tanb * (y - plan.foot) - c.d
				lost += c.d
				n += 1
				if y < plan.ft_u[i] + FRONT_BAND_M:
					best = maxf(best, wall + z)
			y += 1.0
		f.vfront[i] = best if best > -INF else NAN
		f.lost[i] = lost / maxf(n, 1)
	return f


## The rocks at the foot of the formation carved as [param cs], resting on [param ground] (world y at x, z: the cut
## seabed).
static func place(cs: RockCarve.Cells, ground: Callable) -> Array[Rock]:
	var plan: RockCarvePlan = cs.plan
	var out: Array[Rock] = []
	var n: int = plan.n_l
	if n < 2:
		return out
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, 99])
	var fc: Face = face(cs)
	var hgt: PackedFloat32Array = plan.drop_u
	var ok: PackedByteArray = PackedByteArray()
	ok.resize(n)
	var lost_max: float = 0.0
	for i: int in n:
		var good: bool = not is_nan(fc.vfront[i]) and plan.w_end(plan.us[i]) > MIN_W_END and hgt[i] > MIN_DROP_M
		ok[i] = 1 if good else 0
		if good:
			lost_max = maxf(lost_max, fc.lost[i])
	# Weight along the face: more where more broke away, and by the height squared.
	var cum: PackedFloat32Array = PackedFloat32Array()
	cum.resize(n)
	var total: float = 0.0
	var h2: float = 0.0
	var h_max: float = 0.0
	for i: int in n:
		if ok[i] == 1:
			total += (0.25 + fc.lost[i] / maxf(lost_max, 1.0e-6)) * hgt[i] * hgt[i]
			h2 += hgt[i] * hgt[i]
			h_max = maxf(h_max, hgt[i])
		cum[i] = total
	if total <= 0.0:
		return out
	var du: float = plan.ds
	var span: float = plan.us[n - 1] - plan.us[0]
	# Clumps under the places that lost the most.
	var slides: PackedFloat32Array = PackedFloat32Array()
	for k: int in maxi(4, int(n * du / 90.0)):
		slides.append(plan.us[_pick(rng, cum, total)])
	var budget: float = VOLUME * h2 * du
	var draws: Array[Vector3] = []
	while budget > 0.0 and draws.size() < MOST:
		var u: float
		if rng.randf() < 0.55:
			u = slides[rng.randi_range(0, slides.size() - 1)] + rng.randfn(0.0, 9.0)
			if plan.closed:
				u = plan.us[0] + fposmod(u - plan.us[0], span + du)
			else:
				u = clampf(u, plan.us[0], plan.us[n - 1])
		else:
			u = plan.us[_pick(rng, cum, total)]
		var i: int = clampi(_search(plan.us, u), 0, n - 1)
		if ok[i] == 0:
			continue
		var h: float = hgt[i]
		var k: int = negative_binomial(rng, R, H0 / (H0 + pow(h, POWER)))
		var size: float = minf(UNIT_M * (1 + k), BIGGEST * h) * (0.85 + 0.3 * rng.randf())
		draws.append(Vector3(size, u, i))
		budget -= 0.35 * size * size * size
	# The big ones land first; the small fill in round them. Ties keep the draw order.
	var order: Array = range(draws.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		return draws[a].x > draws[b].x or (draws[a].x == draws[b].x and a < b))
	# The pile's top (world y) by world cell, over the ground there.
	var pile: Dictionary = {}
	var floor: Dictionary = {}
	for di: int in order:
		var dr: Vector3 = draws[di]
		var want: float = dr.x
		var u: float = dr.y
		var i: int = int(dr.z)
		var reach: float = REACH * hgt[i]
		var d: float = want * 0.3 + _exponential(rng, reach * (0.35 + 0.65 * sqrt(minf(1.0, 2.0 / maxf(want, 0.3)))))
		if d > 2.0 * reach + want:
			continue
		var vf: float = -INF
		for q: int in range(maxi(i - 3, 0), mini(i + 4, n)):
			if not is_nan(fc.vfront[q]):
				vf = maxf(vf, fc.vfront[q])
		var p: Vector2 = plan.xz(u, vf + d)
		var half: int = maxi(1, int(want * FOOTPRINT / PILE_STEP_M))
		var c: Vector2i = _roll(pile, floor, ground, Vector2i(roundi(p.x / PILE_STEP_M), roundi(p.y / PILE_STEP_M)), half)
		var foot: PackedFloat32Array = PackedFloat32Array()
		for a: int in range(c.x - half, c.x + half + 1):
			for b: int in range(c.y - half, c.y + half + 1):
				var key: Vector2i = Vector2i(a, b)
				foot.append(pile.get(key, _floor(floor, ground, key)) as float)
		# It settles no higher than what lies under its middle (a small rock does not bridge the gap between two domes).
		var core: int = int(want * CORE / PILE_STEP_M)
		var under: float = -INF
		for a: int in range(c.x - core, c.x + core + 1):
			for b: int in range(c.y - core, c.y + core + 1):
				var key: Vector2i = Vector2i(a, b)
				under = maxf(under, pile.get(key, _floor(floor, ground, key)) as float)
		var bottom: float = minf(_percentile(foot, PILE_REST), under)
		var lift: float = bottom - _floor(floor, ground, c)
		if lift > 0.25 * hgt[i]:
			continue
		var rad: float = want * 0.5
		var cells: int = ceili(rad / PILE_STEP_M)
		for a: int in range(c.x - cells, c.x + cells + 1):
			for b: int in range(c.y - cells, c.y + cells + 1):
				var t: float = 1.0 - (Vector2(a - c.x, b - c.y) * PILE_STEP_M).length_squared() / (rad * rad)
				if t <= 0.0:
					continue
				var key: Vector2i = Vector2i(a, b)
				pile[key] = maxf(pile.get(key, _floor(floor, ground, key)) as float, bottom + want * PILE_TOP * sqrt(t))
		var r: Rock = Rock.new()
		r.u = u
		r.size = want
		r.cobble = want < COBBLE_M
		r.variant = rng.randi_range(0, 1 << 16)
		var yaw: float = rng.randf_range(0.0, TAU)
		var sd: float = 0.12 + 0.05 * clampf(lift, 0.0, 4.0)
		var tx: float = rng.randfn(0.0, sd)
		var tz: float = rng.randfn(0.0, sd)
		r.basis = Basis(Vector3.RIGHT, tx) * Basis(Vector3.BACK, tz) * Basis(Vector3.UP, yaw)
		r.rest = Vector3(c.x * PILE_STEP_M, bottom - SINK * want, c.y * PILE_STEP_M)
		out.append(r)
	return out


## Detritus on the plates of the rim cap of [param prof] (a profile with a cap), the cap of the formation carved as
## [param cs] (#2470): a few small rocks over the plates that show, crowding towards the rim, each resting on the top of
## the highest plate under it. Much sparser and smaller than the rock at the foot.
static func place_top(cs: RockCarve.Cells, prof: RockCut.Profile) -> Array[Rock]:
	var plan: RockCarvePlan = cs.plan
	var out: Array[Rock] = []
	var cap: RockRim.Cap = prof.cap
	if cap == null or cap.slabs.is_empty():
		return out
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, 101])
	# The plates that show, and where along the rim they lie.
	var shown: Array[RockRim.Slab] = []
	var cen: Array[Vector2] = []
	var length: float = 0.0
	var spans: PackedVector2Array = PackedVector2Array()
	for sl: RockRim.Slab in cap.slabs:
		if not sl.shows:
			continue
		var b: Vector4 = ConvexSolid.box(sl.uw)
		var c: Vector2 = Vector2.ZERO
		for x: Vector2 in sl.uw:
			c += cap.xz(prof, x.x, x.y) / float(sl.uw.size())
		shown.append(sl)
		cen.append(c)
		spans.append(Vector2(b.x, b.y))
	if shown.is_empty():
		return out
	var lo: float = INF
	var hi: float = -INF
	for sp: Vector2 in spans:
		lo = minf(lo, sp.x)
		hi = maxf(hi, sp.y)
	length = hi - lo
	var count: int = mini(TOP_MOST, roundi(TOP_PER_M * length))
	var clumps: PackedVector2Array = PackedVector2Array()  # (u, w)
	for _k: int in maxi(2, int(length / 60.0)):
		clumps.append(Vector2(rng.randf_range(lo, hi), rng.randf_range(0.5, 1.0) * TOP_BACK * cap.rim_w))
	var h: float = TOP_SCALE * cap.rim_w
	var tries: int = 0
	while out.size() < count and tries < 8 * count:
		tries += 1
		var q: Vector2
		if rng.randf() < TOP_CLUMP:
			var cl: Vector2 = clumps[rng.randi_range(0, clumps.size() - 1)]
			q = cl + Vector2(rng.randfn(0.0, 6.0), rng.randfn(0.0, 3.0))
		else:
			q = Vector2(rng.randf_range(lo, hi), _exponential(rng, TOP_BACK * cap.rim_w))
		var k: int = negative_binomial(rng, R, H0 / (H0 + pow(h, POWER)))
		var size: float = minf(TOP_UNIT_M * (1 + k), TOP_BIGGEST * cap.rim_w) * (0.85 + 0.3 * rng.randf())
		# The highest plate under it, with the rock clear of its bevelled edge.
		var top: float = -INF
		for t: int in shown.size():
			var sl: RockRim.Slab = shown[t]
			if q.x < spans[t].x or q.x > spans[t].y or not RockRim._inside(sl.uw, q, -size):
				continue
			var at: Vector2 = cap.xz(prof, q.x, q.y)
			top = maxf(top, sl.top + (at - cen[t]).dot(cap.dip))
		if not is_finite(top):
			continue
		if cs.plan.style.drape:  # the plates fall with the drape (#2484)
			top -= tan(deg_to_rad(cs.plan.style.run_slope_deg)) * q.y
		if not is_finite(top):
			continue
		var at: Vector2 = cap.xz(prof, q.x, q.y)
		var r: Rock = Rock.new()
		r.u = q.x
		r.size = size
		r.cobble = size < COBBLE_M
		r.variant = rng.randi_range(0, 1 << 16)
		var tx: float = rng.randfn(0.0, 0.12)
		var tz: float = rng.randfn(0.0, 0.12)
		r.basis = Basis(Vector3.RIGHT, tx) * Basis(Vector3.BACK, tz) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		r.rest = Vector3(at.x, top - SINK * size, at.y)
		out.append(r)
	return out


## The rocks among [param rocks] whose u lies in [u0, u1).
static func between(rocks: Array[Rock], u0: float, u1: float) -> Array[Rock]:
	var out: Array[Rock] = []
	for r: Rock in rocks:
		if r.u >= u0 and r.u < u1:
			out.append(r)
	return out


## A draw from the negative binomial (failures before [param r] successes, success chance [param p]): Poisson with a
## gamma-distributed mean, as numpy draws it.
static func negative_binomial(rng: RandomNumberGenerator, r: float, p: float) -> int:
	return poisson(rng, gamma(rng, r) * (1.0 - p) / p)


## Gamma with shape [param a] and scale 1 (Marsaglia and Tsang; a shape under 1 is boosted).
static func gamma(rng: RandomNumberGenerator, a: float) -> float:
	if a < 1.0:
		return gamma(rng, a + 1.0) * pow(maxf(rng.randf(), 1.0e-12), 1.0 / a)
	var d: float = a - 1.0 / 3.0
	var c: float = 1.0 / sqrt(9.0 * d)
	while true:
		var x: float = rng.randfn(0.0, 1.0)
		var v: float = 1.0 + c * x
		if v <= 0.0:
			continue
		v = v * v * v
		var w: float = maxf(rng.randf(), 1.0e-12)
		if log(w) < 0.5 * x * x + d - d * v + d * log(v):
			return d * v
	return d


## Poisson with mean [param lam] (Knuth's method, in pieces of at most 30 so it never underflows).
static func poisson(rng: RandomNumberGenerator, lam: float) -> int:
	var k: int = 0
	var left: float = lam
	while left > 0.0:
		var part: float = minf(left, 30.0)
		left -= part
		var l: float = exp(-part)
		var t: float = rng.randf()
		while t > l:
			k += 1
			t *= rng.randf()
	return k


## Where a rock dropped at cell [param c] comes to rest: it steps downhill over the pile (and the ground under it),
## reading the slope across its footprint ([param half] cells either side), while that slope is steeper than
## [constant REPOSE].
static func _roll(pile: Dictionary, memo: Dictionary, ground: Callable, c: Vector2i, half: int) -> Vector2i:
	var at: Vector2i = c
	for k: int in ROLL_MOST:
		var gx: float = (_top(pile, memo, ground, at + Vector2i(half, 0)) - _top(pile, memo, ground, at - Vector2i(half, 0)))
		var gz: float = (_top(pile, memo, ground, at + Vector2i(0, half)) - _top(pile, memo, ground, at - Vector2i(0, half)))
		var grad: Vector2 = Vector2(gx, gz) / (2.0 * half * PILE_STEP_M)
		if grad.length() <= REPOSE:
			break
		var dir: Vector2 = -grad.normalized()
		at += Vector2i(roundi(dir.x), roundi(dir.y))
	return at


static func _top(pile: Dictionary, memo: Dictionary, ground: Callable, key: Vector2i) -> float:
	return pile.get(key, _floor(memo, ground, key)) as float


## The ground (world y) at a pile cell's middle, sampled once.
static func _floor(memo: Dictionary, ground: Callable, key: Vector2i) -> float:
	if not memo.has(key):
		memo[key] = ground.call(key.x * PILE_STEP_M, key.y * PILE_STEP_M) as float
	return memo[key] as float


static func _exponential(rng: RandomNumberGenerator, scale: float) -> float:
	return -log(maxf(1.0 - rng.randf(), 1.0e-12)) * scale


## A sample index drawn by weight, from the running total [param cum].
static func _pick(rng: RandomNumberGenerator, cum: PackedFloat32Array, total: float) -> int:
	return mini(cum.bsearch(rng.randf() * total, false), cum.size() - 1)


## The first index whose value is at least [param x] (numpy's searchsorted).
static func _search(a: PackedFloat32Array, x: float) -> int:
	return a.bsearch(x, true)


static func _percentile(a: PackedFloat32Array, q: float) -> float:
	if a.is_empty():
		return 0.0
	var s: PackedFloat32Array = a.duplicate()
	s.sort()
	var f: float = q * (s.size() - 1)
	var i: int = int(f)
	return lerpf(s[i], s[mini(i + 1, s.size() - 1)], f - i)
