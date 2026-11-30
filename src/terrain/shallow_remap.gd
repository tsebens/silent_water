class_name ShallowRemap
extends RefCounted
## Stage 3b: a bounded monotone remap of the eroded height that guarantees a share of shallow ground. Measures
## the share of cells within the band; if under target, maps heights through a monotone cubic (PCHIP,
## Fritsch-Carlson) through three anchors: the identity at [code]h_q - fade[/code] (slope 1 there, so the join is
## smooth), the target-percentile height [code]h_q[/code] to the band depth, and the highest cell to the
## shallowest depth. Heights at or below the first anchor are copied bit for bit. One pass, deterministic.
## Heights are world y, so shallower is larger.

class Result:
	extends RefCounted
	var height: TerrainGrid = null
	## True when the remap changed the map.
	var applied: bool = false
	var share_before: float = 0.0
	var share_after: float = 0.0
	## Derivative of the mapping over the lifted range (the slope factor); 1 when not applied.
	var max_slope_factor: float = 1.0
	var min_slope_factor: float = 1.0
	var ok: bool = true
	var reasons: PackedStringArray = PackedStringArray()
	var log: PackedStringArray = PackedStringArray()


## Remap [param height] (not modified) and gate the share.
static func run(height: TerrainGrid, rules: ShallowRules) -> Result:
	var r: Result = Result.new()
	r.height = height
	var n: int = height.size()
	r.share_before = share_within(height, rules.band_m)
	r.share_after = r.share_before
	if n > 0 and r.share_before < rules.target_share:
		_apply(height, rules, r)
	r.log.append("shallow: share %.1f %% -> %.1f %% (%s)" % [r.share_before * 100.0, r.share_after * 100.0,
			"remapped, slope factor %.2f..%.2f" % [r.min_slope_factor, r.max_slope_factor] if r.applied else "unchanged"])
	if r.share_after < rules.min_share:
		r.ok = false
		r.reasons.append("shallow share %.1f %% is under the %.1f %% minimum" % [r.share_after * 100.0,
				rules.min_share * 100.0])
	return r


## Share of cells at or above [code]-band_m[/code].
static func share_within(height: TerrainGrid, band_m: float) -> float:
	var n: int = height.size()
	if n == 0:
		return 0.0
	var c: int = 0
	for v: float in height.data:
		if v >= -band_m:
			c += 1
	return float(c) / float(n)


static func _apply(height: TerrainGrid, rules: ShallowRules, r: Result) -> void:
	var n: int = height.size()
	# The quantile value needs only the sorted heights: ties share a value, so their order cannot change it.
	var sorted: PackedFloat32Array = height.data.duplicate()
	sorted.sort()
	var k: int = clampi(ceili(rules.target_share * n), 1, n)
	var h_q: float = sorted[n - k]
	var h_max: float = sorted[n - 1]
	var top: float = -rules.band_m
	if h_q >= top or h_max <= h_q:
		return
	var out_top: float = -rules.shallowest_depth_m
	var x0: float = h_q - rules.fade_m
	var xs: PackedFloat64Array = PackedFloat64Array([x0, h_q, h_max])
	var ys: PackedFloat64Array = PackedFloat64Array([x0, top, out_top])
	var m: PackedFloat64Array = _slopes(xs, ys)
	var g: TerrainGrid = TerrainGrid.create(height.nx, height.nz, height.cell_m)
	g.data = height.data.duplicate()
	var lo: float = INF
	var hi: float = -INF
	for idx: int in range(n):
		var h: float = height.data[idx]
		if h <= x0:
			continue
		g.data[idx] = _eval(xs, ys, m, h)
	for s: float in [m[0], m[1], m[2]]:
		lo = minf(lo, s)
		hi = maxf(hi, s)
	# Cubic Hermite on a monotone segment peaks at an end or in between; sample to report the true range.
	for seg: int in range(2):
		for t: int in range(1, 20):
			var d: float = _deriv(xs, ys, m, seg, float(t) / 20.0)
			lo = minf(lo, d)
			hi = maxf(hi, d)
	r.height = g
	r.applied = true
	r.min_slope_factor = lo
	r.max_slope_factor = hi
	r.share_after = share_within(g, rules.band_m)


## Fritsch-Carlson tangents for three knots; the first tangent is 1 (join the identity), then limited.
static func _slopes(xs: PackedFloat64Array, ys: PackedFloat64Array) -> PackedFloat64Array:
	var d0: float = (ys[1] - ys[0]) / (xs[1] - xs[0])
	var d1: float = (ys[2] - ys[1]) / (xs[2] - xs[1])
	var m0: float = minf(1.0, 3.0 * d0)
	var m1: float = 0.0
	if d0 > 0.0 and d1 > 0.0:
		# Weighted harmonic mean, as scipy's PCHIP for uneven spacing.
		var h0: float = xs[1] - xs[0]
		var h1: float = xs[2] - xs[1]
		var w1: float = 2.0 * h1 + h0
		var w2: float = h1 + 2.0 * h0
		m1 = (w1 + w2) / (w1 / d0 + w2 / d1)
	var m2: float = 1.5 * d1 - 0.5 * m1
	if m2 < 0.0:
		m2 = 0.0
	elif m2 > 3.0 * d1:
		m2 = 3.0 * d1
	return PackedFloat64Array([m0, m1, m2])


static func _eval(xs: PackedFloat64Array, ys: PackedFloat64Array, m: PackedFloat64Array, x: float) -> float:
	var seg: int = 0 if x < xs[1] else 1
	var h: float = xs[seg + 1] - xs[seg]
	var t: float = clampf((x - xs[seg]) / h, 0.0, 1.0)
	var t2: float = t * t
	var t3: float = t2 * t
	var v: float = (2.0 * t3 - 3.0 * t2 + 1.0) * ys[seg] + (t3 - 2.0 * t2 + t) * h * m[seg] \
			+ (-2.0 * t3 + 3.0 * t2) * ys[seg + 1] + (t3 - t2) * h * m[seg + 1]
	return clampf(v, ys[seg], ys[seg + 1])


static func _deriv(xs: PackedFloat64Array, ys: PackedFloat64Array, m: PackedFloat64Array, seg: int, t: float) -> float:
	var h: float = xs[seg + 1] - xs[seg]
	var t2: float = t * t
	var dy: float = ys[seg + 1] - ys[seg]
	return (6.0 * t - 6.0 * t2) * dy / h + (3.0 * t2 - 4.0 * t + 1.0) * m[seg] + (3.0 * t2 - 2.0 * t) * m[seg + 1]
