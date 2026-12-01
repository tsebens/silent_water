extends TestCase
## FlowRouting and MacroErosion (stage 3). Neither touches the scene tree or an autoload.

const PLACEHOLDER: String = "res://src/terrain/placeholder_stations.tres"


## A grid whose height is f(i, j), as a row-major array.
func _make(nx: int, nz: int, f: Callable) -> PackedFloat32Array:
	var a: PackedFloat32Array = PackedFloat32Array()
	a.resize(nx * nz)
	for j: int in range(nz):
		for i: int in range(nx):
			a[j * nx + i] = f.call(i, j)
	return a


func _sum(a: PackedFloat32Array) -> float:
	var s: float = 0.0
	for v: float in a:
		s += v
	return s


## A funnel: a gently sloping plain draining to the middle column, then down. About 12 degrees.
func _funnel(nx: int, nz: int) -> PackedFloat32Array:
	return _make(nx, nz, func(i: int, j: int) -> float:
		return -100.0 - j * 2.0 + absf(i - nx / 2.0) * 1.0)


func test_flow_routing_on_a_plane() -> void:
	var nx: int = 10
	var nz: int = 12
	var h: PackedFloat32Array = _make(nx, nz, func(_i: int, j: int) -> float: return -float(j))
	var fr: FlowRouting.Result = FlowRouting.route(h, nx, nz, 1.0)
	for i: int in range(nx):
		expect_eq(fr.recv[3 * nx + i], 4 * nx + i, "flow goes straight downhill")
		expect_near(fr.acc[(nz - 1) * nx + i], float(nz), 0.001, "the bottom row drains its whole column")
		expect_eq(fr.recv[(nz - 1) * nx + i], (nz - 1) * nx + i, "the lowest row is a sink")
	expect_eq(fr.order[0] / nx, 0, "the order starts at the highest row")


func test_flow_order_is_high_to_low() -> void:
	var h: PackedFloat32Array = _make(20, 20, func(i: int, j: int) -> float: return sin(i * 0.7) * 5.0 + j * 0.3)
	var order: PackedInt32Array = FlowRouting.order_high_to_low(h)
	expect_eq(order.size(), 400)
	for q: int in range(1, order.size()):
		expect(h[order[q - 1]] >= h[order[q]] - 0.00002, "order is non-increasing at %d" % q)


func test_sediment_conserves_volume_on_a_slope() -> void:
	var nx: int = 40
	var nz: int = 60
	var h: PackedFloat32Array = _funnel(nx, nz)
	var er: ErosionRules = ErosionRules.new()
	var res: MacroErosion.Sediment = MacroErosion.route_sediment(h, nx, nz, 10.0, er, PackedFloat32Array())
	var before: float = _sum(h) * 100.0
	var after: float = _sum(res.height) * 100.0
	var moved: float = 0.0
	for k: int in range(h.size()):
		moved += absf(res.height[k] - h[k]) * 100.0
	expect(moved > 100.0, "the route moved material (%.0f m3)" % moved)
	# Tolerance: 0.1% of the volume moved (float32 rounding is far below it).
	expect(absf(after - before) <= moved * 0.001, "volume conserved: %.1f m3 off, tolerance %.1f" % [after - before, moved * 0.001])
	for k: int in range(res.thickness.size()):
		expect(res.thickness[k] >= 0.0, "sediment is non-negative at %d" % k)


func test_ponds_fill_closed_basins_only() -> void:
	var nx: int = 40
	var nz: int = 40
	# A plane draining to +z, with one closed pit (a 9 x 9 hollow, 30 m deep) cut into it.
	var h: PackedFloat32Array = _make(nx, nz, func(i: int, j: int) -> float:
		var base: float = -100.0 - j * 3.0
		if absi(i - 20) <= 4 and absi(j - 15) <= 4:
			base -= 30.0 * (1.0 - maxf(absf(i - 20.0), absf(j - 15.0)) / 5.0)
		return base)
	var er: ErosionRules = ErosionRules.new()
	var p: MacroErosion.Ponds = MacroErosion.pond(h, nx, nz, er)
	var in_pit: int = 0
	for j: int in range(nz):
		for i: int in range(nx):
			var f: float = p.fill[j * nx + i]
			var pit: bool = absi(i - 20) <= 4 and absi(j - 15) <= 4
			expect(f >= 0.0, "fill is non-negative")
			if not pit:
				expect_near(f, 0.0, 0.0001, "open ground (%d, %d) is not ponded" % [i, j])
			elif f > 0.0:
				in_pit += 1
			expect_near(p.height[j * nx + i], h[j * nx + i] + f, 0.0001)
	expect(in_pit > 0, "the pit's floor is filled")
	# The pit has a floor at the lowest, flat after filling; it does not fill past its spill.
	var top: float = -INF
	for k: int in range(h.size()):
		if p.fill[k] > 0.0:
			top = maxf(top, p.height[k])
	expect(top < -100.0 - 11 * 3.0 + 1.0, "the fill stays below the pit's lowest rim")


func test_a_fan_appears_where_a_fed_channel_leaves_steep_ground() -> void:
	var nx: int = 60
	var nz: int = 100
	# Steep (about 35 degrees) funnel for 40 rows, then a gentle plain with the channel running on.
	var h: PackedFloat32Array = _make(nx, nz, func(i: int, j: int) -> float:
		var lateral: float = absf(i - 30.0) * (0.6 if j < 40 else 0.2)
		if j < 40:
			return -j * 7.0 + lateral
		return -40.0 * 7.0 - (j - 40) * 0.3 + lateral)
	var er: ErosionRules = ErosionRules.new()
	var acc: PackedFloat32Array = FlowRouting.route(h, nx, nz, 10.0).acc
	var fs: MacroErosion.FanSet = MacroErosion.place_fans(h, nx, nz, 10.0, acc, er, 5)
	expect(fs.fans.size() >= 1, "a fan was placed (%d)" % fs.fans.size())
	if fs.fans.is_empty():
		return
	var apex: Vector3 = fs.fans[0]
	expect(absf(apex.x - 30.0) <= 4.0, "the fan sits on the channel (column %.0f)" % apex.x)
	expect(apex.y >= 36.0 and apex.y <= 60.0, "the fan sits at the foot of the steep ground (row %.0f)" % apex.y)
	expect(MacroErosion._max_of(fs.deposit) > 0.5, "the fan has body")
	for j: int in range(0, 20):
		for i: int in range(nx):
			expect_near(fs.deposit[j * nx + i], 0.0, 0.0001, "no deposit high on the steep ground")
	for k: int in range(h.size()):
		expect(fs.deposit[k] >= 0.0 and fs.deposit[k] <= 0.045 * 420.0 * 1.3, "deposit stays bounded")
		expect_near(fs.height[k], h[k] + fs.deposit[k], 0.0001)


func test_no_fan_on_a_uniform_slope() -> void:
	var nx: int = 40
	var nz: int = 40
	var h: PackedFloat32Array = _make(nx, nz, func(_i: int, j: int) -> float: return -j * 7.0)
	var acc: PackedFloat32Array = FlowRouting.route(h, nx, nz, 10.0).acc
	var fs: MacroErosion.FanSet = MacroErosion.place_fans(h, nx, nz, 10.0, acc, ErosionRules.new(), 1)
	expect_eq(fs.fans.size(), 0, "no mouth, no fan")


func test_whole_stage_on_the_full_grid() -> void:
	var preset: MapPreset = MapPreset.new()
	var rules: TerrainRules = TerrainRules.new()
	var stations: StationList = load(PLACEHOLDER) as StationList
	var lf: TerrainLandforms.Result = TerrainLandforms.build(preset, rules, stations, 11)
	var a: MacroErosion.Result = MacroErosion.run(lf, preset, rules, 11)
	print("macro erosion on %d x %d cells: %s" % [lf.height.nx, lf.height.nz, "; ".join(a.log)])
	print("  timings ms: %s" % str(a.timings_ms))
	expect_eq(a.height.size(), lf.height.size(), "same shape in and out")
	expect(a.fans.size() > 0, "the full grid grows fans")
	for k: int in range(a.height.size()):
		var y: float = a.height.data[k]
		if y < preset.depth_deep or y > maxf(preset.depth_shallow, -rules.shallow.shallowest_depth_m) or is_nan(y):
			expect(false, "cell %d leaves the depth range (%f)" % [k, y])
			break
	for k: int in range(a.sediment.size()):
		if a.sediment.data[k] < 0.0:
			expect(false, "negative sediment at %d" % k)
			break
	for key: StringName in [&"incise", &"sediment", &"fans", &"ponds", &"mudflats", &"total"]:
		expect(a.timings_ms.has(key), "%s is timed" % key)
	var b: MacroErosion.Result = MacroErosion.run(lf, preset, rules, 11)
	expect_eq(b.height.data, a.height.data, "deterministic for a seed: height")
	expect_eq(b.sediment.data, a.sediment.data, "deterministic for a seed: sediment")
	expect_eq(b.fans, a.fans, "deterministic for a seed: fans")
	var changed: bool = false
	for k: int in range(a.height.size()):
		if absf(a.height.data[k] - lf.height.data[k]) > 0.5:
			changed = true
			break
	expect(changed, "erosion changed the ground")
