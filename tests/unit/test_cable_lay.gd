extends TestCase
## CableLay: a cable settles on its supports without bending tighter than its radius.


func _line(n: int, step: float) -> PackedFloat64Array:
	var d: PackedFloat64Array = PackedFloat64Array()
	for i: int in n:
		d.append(i * step)
	return d


func _flat(n: int, h: float) -> PackedFloat64Array:
	var s: PackedFloat64Array = PackedFloat64Array()
	s.resize(n)
	s.fill(h)
	return s


func test_even_ground_is_followed_exactly() -> void:
	var d: PackedFloat64Array = _line(80, 0.5)
	var s: PackedFloat64Array = PackedFloat64Array()
	for i: int in 80:
		s.append(-100.0 + 0.2 * d[i])  # a steady slope
	var y: PackedFloat64Array = CableLay.settle(d, s, 2.0)
	for i: int in 80:
		expect_near(y[i], s[i], 1.0e-6)


func test_a_spike_is_crossed_in_an_arc_that_touches_only_its_top() -> void:
	var d: PackedFloat64Array = _line(81, 0.25)
	var s: PackedFloat64Array = _flat(81, 0.0)
	s[40] = 0.5
	var radius: float = 2.0
	var y: PackedFloat64Array = CableLay.settle(d, s, radius)
	expect_near(y[40], 0.5, 1.0e-6, "rests on the top")
	expect(y[39] > 0.3 and y[41] > 0.3, "leaves the ground either side (%.3f)" % y[39])
	expect_near(y[0], 0.0, 1.0e-6, "back on the ground further off")
	expect_near(y[80], 0.0, 1.0e-6)
	for i: int in 81:
		expect(y[i] >= s[i] - 1.0e-9, "never below its support")
	expect(CableLay.max_curvature(d, y) <= 1.0 / radius + 1.0e-3, "no bend tighter than the radius (%.4f)" % CableLay.max_curvature(d, y))


func test_a_narrow_trench_is_bridged_and_a_wide_one_is_entered() -> void:
	var d: PackedFloat64Array = _line(161, 0.25)
	var radius: float = 4.0
	var narrow: PackedFloat64Array = _flat(161, 0.0)
	for i: int in range(78, 83):  # 1 m wide, 2 m deep
		narrow[i] = -2.0
	var y: PackedFloat64Array = CableLay.settle(d, narrow, radius)
	expect(y[80] > -0.1, "spans a 1 m trench almost level (%.3f)" % y[80])
	expect(CableLay.max_curvature(d, y) <= 1.0 / radius + 1.0e-3)
	var wide: PackedFloat64Array = _flat(161, 0.0)
	for i: int in range(40, 121):  # 20 m wide, 1 m deep
		wide[i] = -1.0
	var w: PackedFloat64Array = CableLay.settle(d, wide, radius)
	expect_near(w[80], -1.0, 1.0e-6, "lies on the floor of a wide trench")
	expect(w[41] > -1.0 + 0.5, "comes down the wall in a curve, not a corner (%.3f)" % w[41])
	expect(CableLay.max_curvature(d, w) <= 1.0 / radius + 1.0e-3)
	for i: int in 161:
		expect(w[i] >= wide[i] - 1.0e-9)


func test_a_ledge_is_left_flat_and_a_ridge_is_crossed_at_its_top() -> void:
	var d: PackedFloat64Array = _line(161, 0.25)
	var radius: float = 4.0
	var ledge: PackedFloat64Array = _flat(161, 0.0)
	for i: int in range(80, 161):
		ledge[i] = -1.0
	var y: PackedFloat64Array = CableLay.settle(d, ledge, radius)
	for i: int in range(0, 80):
		expect(y[i] < 0.05, "no hump before the drop (%.3f at %d)" % [y[i], i])
	expect_near(y[160], -1.0, 1.0e-6, "down on the lower ground")
	expect(CableLay.max_curvature(d, y) <= 1.0 / radius + 1.0e-3, "bend %.4f" % CableLay.max_curvature(d, y))
	var ridge: PackedFloat64Array = PackedFloat64Array()
	for i: int in 161:
		ridge.append(-absf(d[i] - 20.0))  # 45 degrees up, 45 degrees down
	var r: PackedFloat64Array = CableLay.settle(d, ridge, radius)
	expect_near(r[80], 0.0, 1.0e-6, "touches the top")
	var highest: float = -INF
	for i: int in 161:
		highest = maxf(highest, r[i])
		expect(r[i] >= ridge[i] - 1.0e-9)
	expect(highest < 0.05, "and does not climb above it (%.3f)" % highest)
	expect(r[70] > ridge[70] + 0.3, "standing off the flanks near the top")
	expect_near(r[0], ridge[0], 1.0e-6, "back on the slope further down")
	expect(CableLay.max_curvature(d, r) <= 1.0 / radius + 1.0e-3)


func test_a_stiffer_cable_spans_more() -> void:
	var d: PackedFloat64Array = _line(161, 0.25)
	var s: PackedFloat64Array = _flat(161, 0.0)
	for i: int in range(70, 91):  # 5 m wide, 3 m deep
		s[i] = -3.0
	var soft: PackedFloat64Array = CableLay.settle(d, s, 1.5)
	var stiff: PackedFloat64Array = CableLay.settle(d, s, 4.0)
	expect(stiff[80] > soft[80] + 0.2, "the stiffer cable sags less (%.3f vs %.3f)" % [stiff[80], soft[80]])


func test_uneven_spacing_and_repeated_samples_are_handled() -> void:
	var d: PackedFloat64Array = PackedFloat64Array([0.0, 0.5, 0.5, 0.9, 1.6, 2.0, 2.0, 2.7, 3.5, 4.0, 4.4, 5.0])
	var s: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.4, 0.4, 0.0, 0.0, 0.0, 0.0, 0.0])
	var y: PackedFloat64Array = CableLay.settle(d, s, 2.0)
	expect_eq(y.size(), d.size())
	for i: int in y.size():
		expect(y[i] >= s[i] - 1.0e-9 and is_finite(y[i]), "sample %d" % i)
	expect_near(y[5], 0.4, 1.0e-3)


func test_a_clamped_cable_leaves_level_and_bends_down_at_its_limit() -> void:
	# A gland's plug end 0.4 m over flat ground at x = 0, held level behind it (x < 0).
	var dist: PackedFloat64Array = PackedFloat64Array()
	var support: PackedFloat64Array = PackedFloat64Array()
	for i: int in range(-16, 41):
		dist.append(i * 0.5)
		support.append(0.4 if i <= 0 else 0.0)
	var r: float = 4.0
	var y: PackedFloat64Array = CableLay.settle(dist, support, r, PackedInt32Array([16]))
	expect(absf(y[16] - 0.4) < 1.0e-6, "held at the tip: %f" % y[16])
	expect(absf(y[17] - (0.4 - 0.25 / (2.0 * r))) < 1.0e-3, "leaves level, then the tightest bend: %f" % y[17])
	expect(CableLay.max_curvature(dist, y) <= 1.0 / r + 1.0e-3)
	var down: float = INF
	for i: int in range(17, y.size()):
		if y[i] <= 1.0e-4:
			down = dist[i]
			break
	expect(down <= 2.0 * sqrt(r * 0.4) + 0.5, "on the ground %.2f m out" % down)
	for i: int in range(y.size()):
		expect(y[i] >= support[i] - 1.0e-6)
