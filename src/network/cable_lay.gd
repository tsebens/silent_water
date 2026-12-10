class_name CableLay
extends RefCounted
## How a heavy cable settles on what lies under it, in the vertical plane along its route. Static helpers.
##
## The cable is given a support height at each sample: the lowest its centre could sit there (the ground, less what
## it sinks, or the top of a cable it crosses). It cannot bend more tightly than its bend radius, so it does not
## follow every bump: it arcs over a crest, touching only the top, and bridges a hollow too narrow to sag into.
## [method settle] returns the lowest line that is nowhere below its support and nowhere bent past the limit.


## Settled centre heights for a cable with samples at [param dist] metres along its route (increasing) resting on
## [param support], bent no tighter than [param bend_radius] metres. [param clamps] are samples where the cable is
## held level (the tip of a gland's stub): it leaves them level and bends down from there, never tilted.
static func settle(dist: PackedFloat64Array, support: PackedFloat64Array, bend_radius: float,
		clamps: PackedInt32Array = PackedInt32Array()) -> PackedFloat64Array:
	if dist.size() < 3 or bend_radius <= 0.0:
		return support.duplicate()
	var d: PackedFloat64Array = _strictly_increasing(dist)
	var k: float = 1.0 / bend_radius
	return sag(d, crown(d, support, k, clamps), k)


## A line over [param support] that never curves downward more sharply than [param curvature] (1/m). Wherever the
## support turns down too sharply for the cable (a crest, a spike, the lip of a ledge), a cap of that curvature is
## set on it, most prominent first and tilted to stand as little above the ground either side as it can; a sample
## already under a cap needs none. Ground the cable can follow is left exactly as it is. A sample in [param clamps]
## gets a level cap first, whatever the ground beside it.
static func crown(dist: PackedFloat64Array, support: PackedFloat64Array, curvature: float,
		clamps: PackedInt32Array = PackedInt32Array()) -> PackedFloat64Array:
	var n: int = dist.size()
	var out: PackedFloat64Array = support.duplicate()
	if n < 3:
		return out
	var a: float = curvature * 0.5
	# How far each sample stands above the caps that fit under the support: zero where the cable can follow.
	var under: PackedFloat64Array = _negated(envelope(dist, _negated(envelope(dist, support, a)), a))
	var sharp: Array[int] = []
	for i: int in n:
		if support[i] - under[i] > TOLERANCE:
			sharp.append(i)
	sharp.sort_custom(func(p: int, q: int) -> bool:
		var rp: float = support[p] - under[p]
		var rq: float = support[q] - under[q]
		return rp > rq if rp != rq else p < q)
	var window: float = 2.0 / curvature
	var held: Dictionary = {}
	for j: int in clamps:
		if j >= 0 and j < n:
			held[j] = true
	var order: Array[int] = []
	for j: int in clamps:
		if held.has(j) and not order.has(j):
			order.append(j)
	for j: int in sharp:
		if not held.has(j):
			order.append(j)
	for j: int in order:
		if not held.has(j) and out[j] > support[j] + TOLERANCE:
			continue
		var tilt: float = 0.0 if held.has(j) else _best_tilt(dist, support, j, a, window)
		for side: int in [-1, 1]:
			var below: int = 0
			var i: int = j + side
			while i >= 0 and i < n and below < 8:
				var dx: float = dist[i] - dist[j]
				var cap: float = support[j] + tilt * dx - a * dx * dx
				if cap > out[i]:
					out[i] = cap
					below = 0
				else:
					below += 1
				i += side
	return out


const TOLERANCE: float = 1.0e-4
const MAX_TILT: float = 3.0


## The tilt of the cap on sample [param j] that stands least above the support: the sum of its greatest height over
## the ground to the left and to the right, within [param window] metres, is smallest.
static func _best_tilt(dist: PackedFloat64Array, support: PackedFloat64Array, j: int, a: float, window: float) -> float:
	var n: int = dist.size()
	if j == 0:
		return clampf((support[1] - support[0]) / (dist[1] - dist[0]), -MAX_TILT, MAX_TILT)
	if j == n - 1:
		return clampf((support[j] - support[j - 1]) / (dist[j] - dist[j - 1]), -MAX_TILT, MAX_TILT)
	var left: float = clampf((support[j] - support[j - 1]) / (dist[j] - dist[j - 1]), -MAX_TILT, MAX_TILT)
	var right: float = clampf((support[j + 1] - support[j]) / (dist[j + 1] - dist[j]), -MAX_TILT, MAX_TILT)
	var lo: float = minf(left, right)
	var hi: float = maxf(left, right)
	var first: int = j
	while first > 0 and dist[j] - dist[first - 1] <= window:
		first -= 1
	var last: int = j
	while last < n - 1 and dist[last + 1] - dist[j] <= window:
		last += 1
	const GOLD: float = 0.381966
	var t1: float = lo + (hi - lo) * GOLD
	var t2: float = hi - (hi - lo) * GOLD
	var g1: float = _stand(dist, support, j, a, t1, first, last)
	var g2: float = _stand(dist, support, j, a, t2, first, last)
	for step: int in 12:
		if hi - lo < 1.0e-3:
			break
		if g1 <= g2:
			hi = t2
			t2 = t1
			g2 = g1
			t1 = lo + (hi - lo) * GOLD
			g1 = _stand(dist, support, j, a, t1, first, last)
		else:
			lo = t1
			t1 = t2
			g1 = g2
			t2 = hi - (hi - lo) * GOLD
			g2 = _stand(dist, support, j, a, t2, first, last)
	return (lo + hi) * 0.5


static func _stand(dist: PackedFloat64Array, support: PackedFloat64Array, j: int, a: float, tilt: float, first: int,
		last: int) -> float:
	var left: float = 0.0
	var right: float = 0.0
	for i: int in range(first, last + 1):
		var dx: float = dist[i] - dist[j]
		var over: float = support[j] + tilt * dx - a * dx * dx - support[i]
		if i < j:
			left = maxf(left, over)
		elif i > j:
			right = maxf(right, over)
	return left + right


## For every sample, the least of f_j + a (x - x_j)^2 over all samples j: the lower envelope of a parabola of
## curvature 2a hung from each sample (Felzenszwalb and Huttenlocher's distance transform, on uneven spacing).
static func envelope(dist: PackedFloat64Array, f: PackedFloat64Array, a: float) -> PackedFloat64Array:
	var n: int = dist.size()
	var out: PackedFloat64Array = PackedFloat64Array()
	out.resize(n)
	if n == 0:
		return out
	var d0: float = dist[0]
	var v: PackedInt32Array = PackedInt32Array()
	var z: PackedFloat64Array = PackedFloat64Array()
	v.resize(n)
	z.resize(n + 1)
	var top: int = 0
	v[0] = 0
	z[0] = -INF
	z[1] = INF
	for q: int in range(1, n):
		var xq: float = dist[q] - d0
		var s: float = 0.0
		while true:
			var p: int = v[top]
			var xp: float = dist[p] - d0
			s = ((f[q] + a * xq * xq) - (f[p] + a * xp * xp)) / (2.0 * a * (xq - xp))
			if s <= z[top] and top > 0:
				top -= 1
				continue
			break
		top += 1
		v[top] = q
		z[top] = s
		z[top + 1] = INF
	var k: int = 0
	for i: int in n:
		var x: float = dist[i] - d0
		while z[k + 1] < x:
			k += 1
		var xv: float = dist[v[k]] - d0
		out[i] = f[v[k]] + a * (x - xv) * (x - xv)
	return out


static func _negated(f: PackedFloat64Array) -> PackedFloat64Array:
	var out: PackedFloat64Array = f.duplicate()
	for i: int in out.size():
		out[i] = -out[i]
	return out


## The lowest line over [param height] that never curves upward more sharply than [param curvature] (1/m): where
## the ground dips faster than the cable can follow, the cable spans the dip in its tightest sag.
static func sag(dist: PackedFloat64Array, height: PackedFloat64Array, curvature: float) -> PackedFloat64Array:
	var n: int = dist.size()
	var out: PackedFloat64Array = PackedFloat64Array()
	out.resize(n)
	if n == 0:
		return out
	var a: float = curvature * 0.5
	var d0: float = dist[0]
	# With the tightest sag taken out (w = y - a x^2), "never curves upward past the limit" is "w is concave": the
	# answer is the upper hull of w, put back.
	var hull: PackedInt32Array = PackedInt32Array()
	for i: int in n:
		var xi: float = dist[i] - d0
		var wi: float = height[i] - a * xi * xi
		while hull.size() >= 2:
			var p: int = hull[hull.size() - 2]
			var q: int = hull[hull.size() - 1]
			var xp: float = dist[p] - d0
			var xq: float = dist[q] - d0
			var wp: float = height[p] - a * xp * xp
			var wq: float = height[q] - a * xq * xq
			if (xq - xp) * (wi - wp) - (wq - wp) * (xi - xp) >= 0.0:
				hull.resize(hull.size() - 1)
			else:
				break
		hull.append(i)
	var h: int = 0
	for i: int in n:
		while h + 1 < hull.size() - 1 and hull[h + 1] <= i:
			h += 1
		var p: int = hull[h]
		var q: int = hull[mini(h + 1, hull.size() - 1)]
		var x: float = dist[i] - d0
		var xp: float = dist[p] - d0
		var wp: float = height[p] - a * xp * xp
		var w: float = wp
		if q != p:
			var xq: float = dist[q] - d0
			var wq: float = height[q] - a * xq * xq
			w = lerpf(wp, wq, (x - xp) / (xq - xp))
		out[i] = maxf(w + a * x * x, height[i])
	return out


## The sharpest bend (1/m, always positive) of a line with heights [param y] at [param dist].
static func max_curvature(dist: PackedFloat64Array, y: PackedFloat64Array) -> float:
	var worst: float = 0.0
	for i: int in range(1, dist.size() - 1):
		var h0: float = dist[i] - dist[i - 1]
		var h1: float = dist[i + 1] - dist[i]
		if h0 <= 1.0e-6 or h1 <= 1.0e-6:
			continue
		worst = maxf(worst, absf(2.0 * ((y[i + 1] - y[i]) / h1 - (y[i] - y[i - 1]) / h0) / (h0 + h1)))
	return worst


static func _strictly_increasing(dist: PackedFloat64Array) -> PackedFloat64Array:
	var out: PackedFloat64Array = dist.duplicate()
	for i: int in range(1, out.size()):
		out[i] = maxf(out[i], out[i - 1] + 1.0e-4)
	return out
