extends TestCase
## RockFormations (M36.1, #2409): finding and framing the cliff faces that carry a rock formation.

const CELL_M: float = 10.0


## A grid of nx by nz cells whose height is `fn` of world (x, z).
func _grid(nx: int, nz: int, fn: Callable) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(nx, nz, CELL_M)
	for j: int in nz:
		for i: int in nx:
			var w: Vector2 = g.cell_to_world(i, j)
			g.set_cell(i, j, fn.call(w.x, w.y) as float)
	return g


## A straight scarp along x at z = 0: the ground steps down `drop` metres to +z over about 40 m.
func _scarp(drop: float = 50.0) -> TerrainGrid:
	return _grid(40, 30, func(_x: float, z: float) -> float:
		return -100.0 - drop * smoothstep(-20.0, 20.0, z))


## A round mesa 60 m high, radius 120 m, on flat ground.
func _mesa() -> TerrainGrid:
	return _grid(50, 50, func(x: float, z: float) -> float:
		return -200.0 + 60.0 * (1.0 - smoothstep(100.0, 140.0, Vector2(x, z).length())))


func _find(g: TerrainGrid, rules: RockFormationRules = null, placements: Dictionary = {}, fields: Dictionary = {},
		forms: Array[TerrainLandforms.Form] = [], seed_value: int = 7) -> RockFormations.Result:
	var r: RockFormationRules = rules if rules != null else RockFormationRules.new()
	return RockFormations.find(g, forms, fields, placements, r, seed_value)


func test_a_straight_scarp_gives_one_open_guide_along_it() -> void:
	var res: RockFormations.Result = _find(_scarp())
	expect_eq(res.formations.size(), 1, "one formation: %s" % res.log)
	if res.formations.is_empty():
		return
	var fm: RockFormations.Formation = res.formations[0]
	expect(not fm.closed, "open")
	expect(fm.length_m() > 250.0, "runs most of the scarp's 400 m: %.0f" % fm.length_m())
	var mid: int = fm.size() / 2
	expect(absf(fm.line[mid].y) < 6.0, "stands on the scarp's middle: z %.1f" % fm.line[mid].y)
	expect(fm.normal[mid].y > 0.95, "the normal points out of the face, downslope (+z): %s" % fm.normal[mid])
	expect(absf(fm.tangent[mid].x) > 0.95, "the tangent runs along x: %s" % fm.tangent[mid])
	expect(absf(fm.drop(mid) - 50.0) < 15.0, "drop about 50 m: %.1f" % fm.drop(mid))
	expect(fm.foot_v[mid] > 10.0 and fm.foot_v[mid] < 40.0, "the foot lies out in front: %.1f" % fm.foot_v[mid])
	expect(fm.top[mid] > fm.foot[mid], "top above foot")


func test_samples_are_evenly_spaced_and_frames_unit() -> void:
	var fm: RockFormations.Formation = _find(_scarp()).formations[0]
	for i: int in range(1, fm.size()):
		expect(absf(fm.line[i].distance_to(fm.line[i - 1]) - fm.step_m) < 0.05, "spacing at %d" % i)
		if absf(fm.line[i].distance_to(fm.line[i - 1]) - fm.step_m) >= 0.05:
			return
	for i: int in fm.size():
		expect(absf(fm.normal[i].length() - 1.0) < 1.0e-3 and absf(fm.normal[i].dot(fm.tangent[i])) < 1.0e-3,
				"unit, square frame at %d" % i)


func test_a_mesa_gives_a_closed_ring_facing_out() -> void:
	var res: RockFormations.Result = _find(_mesa())
	expect_eq(res.formations.size(), 1, "one ring: %s" % res.log)
	if res.formations.is_empty():
		return
	var fm: RockFormations.Formation = res.formations[0]
	expect(fm.closed, "closed")
	expect(absf(fm.length_m() - TAU * 120.0) < 60.0, "round the rim: %.0f m" % fm.length_m())
	var outward: int = 0
	for i: int in fm.size():
		if fm.normal[i].dot(fm.line[i].normalized()) > 0.8:
			outward += 1
	expect(outward > fm.size() * 9 / 10, "normals point out from the mesa: %d of %d" % [outward, fm.size()])
	expect(absf(fm.line[0].distance_to(fm.line[fm.size() - 1]) - fm.step_m) < 0.1, "the last sample joins the first")


func test_a_pad_keeps_the_rock_away() -> void:
	var pl: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
	pl.id = &"site"
	pl.x = 0.0
	pl.z = 0.0
	pl.footprint_m = 30.0
	var rules: RockFormationRules = RockFormationRules.new()
	var res: RockFormations.Result = _find(_scarp(), rules, {&"site": pl})
	expect(not res.formations.is_empty(), "the rest of the scarp is still dressed")
	var clear: float = pl.footprint_m + rules.pad_clear_m - CELL_M * 1.5
	for fm: RockFormations.Formation in res.formations:
		for p: Vector2 in fm.line:
			expect(p.length() > clear, "no guide within %.0f m of the pad: %s" % [clear, p])
			if p.length() <= clear:
				return


func test_a_wall_on_a_chasm_is_a_chasm_wall() -> void:
	var g: TerrainGrid = _scarp()
	var chasm: TerrainGrid = TerrainGrid.create(g.nx, g.nz, CELL_M, 0.0)
	var res: RockFormations.Result = _find(g, null, {}, {&"chasm": chasm})
	expect_eq(res.formations.size(), 1, "the wall is dressed: %s" % res.log)
	if not res.formations.is_empty():
		expect_eq(res.formations[0].kind, &"chasm", "and is a chasm wall")
	var far: TerrainGrid = TerrainGrid.create(g.nx, g.nz, CELL_M, 500.0)
	res = _find(g, null, {}, {&"chasm": far})
	expect(not res.formations.is_empty() and res.formations[0].kind == &"cliff", "far from a chasm it is a cliff")
	var rules: RockFormationRules = RockFormationRules.new()
	rules.chasm_walls = false
	expect(_find(g, rules, {}, {&"chasm": chasm}).formations.is_empty(), "with chasm walls off it is left bare")


func test_seamount_flanks_are_left_for_later() -> void:
	var mount: TerrainLandforms.Form = TerrainLandforms.Form.new()
	mount.kind = &"seamount"
	mount.pts = PackedVector2Array([Vector2.ZERO])
	mount.size = 120.0
	var forms: Array[TerrainLandforms.Form] = [mount]
	expect(_find(_mesa(), null, {}, {}, forms).formations.is_empty(), "a seamount's flank is not dressed")


func test_low_short_and_gentle_ground_is_left_bare() -> void:
	expect(_find(_scarp(4.0)).formations.is_empty(), "a 4 m step is too low")
	var gentle: TerrainGrid = _grid(40, 30, func(_x: float, z: float) -> float: return -100.0 - 0.2 * z)
	expect(_find(gentle).formations.is_empty(), "an 11 degree slope is not a cliff")
	var rules: RockFormationRules = RockFormationRules.new()
	rules.min_length_m = 1000.0
	expect(_find(_scarp(), rules).formations.is_empty(), "shorter than the minimum length")
	rules = RockFormationRules.new()
	rules.enabled = false
	expect(_find(_scarp(), rules).formations.is_empty(), "off")


func test_same_inputs_same_formations_and_seeds_differ() -> void:
	var a: RockFormations.Result = _find(_scarp(), null, {}, {}, [], 11)
	var b: RockFormations.Result = _find(_scarp(), null, {}, {}, [], 11)
	var c: RockFormations.Result = _find(_scarp(), null, {}, {}, [], 12)
	expect_eq(a.formations.size(), b.formations.size(), "same count")
	if a.formations.is_empty() or b.formations.is_empty() or c.formations.is_empty():
		return
	expect(a.formations[0].line == b.formations[0].line and a.formations[0].top == b.formations[0].top,
			"same guide and band")
	expect_eq(a.formations[0].seed_value, b.formations[0].seed_value, "same sub-seed")
	expect(a.formations[0].seed_value != c.formations[0].seed_value, "another terrain seed, another sub-seed")
	expect(RockFormations.sub_seed(11, 0) != RockFormations.sub_seed(11, 1), "each formation its own sub-seed")


func test_point_follows_the_guide_and_its_normal() -> void:
	var fm: RockFormations.Formation = _find(_scarp()).formations[0]
	var mid: int = fm.size() / 2
	var u: float = mid * fm.step_m
	expect(fm.point(u, 0.0).distance_to(fm.line[mid]) < 1.0e-3, "u lands on its sample")
	expect(fm.point(u, 10.0).distance_to(fm.line[mid] + fm.normal[mid] * 10.0) < 1.0e-3, "v goes out along the normal")
	var ring: RockFormations.Formation = _find(_mesa()).formations[0]
	expect(ring.point(ring.length_m() + 3.0, 0.0).distance_to(ring.point(3.0, 0.0)) < 0.05, "a ring wraps round")


func test_resample_and_smooth_helpers() -> void:
	var l: PackedVector2Array = PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var r: PackedVector2Array = RockFormations.resample(l, false, 2.5)
	expect_eq(r.size(), 5, "0, 2.5, 5, 7.5, 10")
	var v: PackedFloat32Array = PackedFloat32Array([0, 0, 0, 10, 0, 0, 0])
	var s: PackedFloat32Array = RockFormations.smooth_values(v, false, 1.0)
	expect(s[3] < 10.0 and s[2] > 0.0 and absf(s[0] + s[1] + s[2] + s[3] + s[4] + s[5] + s[6] - 10.0) < 0.5,
			"spreads the peak and keeps its mass")


func test_uncurl_cuts_a_small_loop_and_keeps_a_big_one() -> void:
	var p: PackedVector2Array = PackedVector2Array()
	for k: int in 20:
		p.append(Vector2(k * 2.0, 0.0))
	# A curl: up, back and down across the line just walked.
	for q: Vector2 in [Vector2(40, 4), Vector2(36, 6), Vector2(34, 2), Vector2(35, -2)]:
		p.append(q)
	for k: int in 10:
		p.append(Vector2(36.0 + k * 2.0, -4.0))
	var u: PackedVector2Array = RockFormations.uncurl(p, false, 20)
	expect(u.size() < p.size(), "the curl is cut out: %d of %d" % [u.size(), p.size()])
	for q: Vector2 in u:
		expect(q.y < 3.0, "no point left on the curl: %s" % q)
		if q.y >= 3.0:
			return
	expect_eq(RockFormations.uncurl(p, false, 2).size(), p.size(), "a loop longer than the limit stays")
