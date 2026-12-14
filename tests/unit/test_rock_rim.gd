extends TestCase
## RockRim (M36.7, #2415): the rim cap of very large slabs behind the top of a chasm wall, and the silt cleared to it.

const CELL_M: float = 10.0
static var _got: Array = []


## A straight chasm along x: a plateau at -100, walls at z = -60 and z = 60 falling 80 m over about 20 m to a floor
## at -180. The chasm field is 0 on its floor.
static func _chasm() -> Array:
	var g: TerrainGrid = TerrainGrid.create(64, 48, CELL_M)
	var f: TerrainGrid = TerrainGrid.create(64, 48, CELL_M)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			var d: float = absf(p.y) - 60.0
			g.data[g.index(i, j)] = -180.0 + 80.0 * smoothstep(-10.0, 10.0, d) + 3.0 * sin(p.x / 41.0)
			f.data[f.index(i, j)] = maxf(absf(p.y) - 45.0, 0.0)
	return [g, f]


## The chasm's formations with their cuts, and the cut result: [formations, RockCut.Result, ground, chasm field].
static func _cut(rules: RockFormationRules = null) -> Array:
	if rules == null and not _got.is_empty():
		return _got
	var r: RockFormationRules = rules if rules != null else RockFormationRules.new()
	var gf: Array = _chasm()
	var g: TerrainGrid = gf[0]
	var found: RockFormations.Result = RockFormations.find(g, [], {&"chasm": gf[1]}, {}, r, 11)
	var res: RockCut.Result = RockCut.run(found.formations, g, r)
	for k: int in found.formations.size():
		found.formations[k].cut = res.profiles[k]
	var out: Array = [found.formations, res, g, gf[1]]
	if rules == null:
		_got = out
	return out


func _caps(fms: Array[RockFormations.Formation]) -> Array[RockCut.Profile]:
	var out: Array[RockCut.Profile] = []
	for fm: RockFormations.Formation in fms:
		if fm.cut != null and fm.cut.cap != null:
			out.append(fm.cut)
	return out


func test_both_walls_of_a_chasm_get_a_cap_of_large_slabs() -> void:
	var got: Array = _cut()
	var fms: Array[RockFormations.Formation] = got[0]
	expect_eq(fms.size(), 2, "both walls are found")
	for fm: RockFormations.Formation in fms:
		expect_eq(fm.kind, &"chasm", "each is a chasm wall")
	var caps: Array[RockCut.Profile] = _caps(fms)
	expect_eq(caps.size(), 2, "each has a cap")
	for p: RockCut.Profile in caps:
		var cap: RockRim.Cap = p.cap
		expect(cap.slabs.size() >= 6, "a cap of several slabs: %d" % cap.slabs.size())
		expect_near(cap.rim_w, 0.5 * 80.0, 15.0, "slabs about half the wall's height across")
		# Cracks break many into smaller pieces, but about half the cap is in large slabs.
		var big: float = 0.0
		var all: float = 0.0
		for s: RockRim.Slab in cap.slabs:
			var a: float = ConvexSolid.area(s.uw)
			all += a
			big += a if a > 0.25 * cap.rim_w * cap.rim_w else 0.0
		expect(big >= 0.4 * all, "much of the cap is large slabs: %.0f of %.0f m2" % [big, all])


func test_slabs_lie_behind_the_rim_on_its_level_and_none_floats() -> void:
	var got: Array = _cut()
	var fms: Array[RockFormations.Formation] = got[0]
	var field: RockCut.Field = RockCut.Field.make(fms)
	var g: TerrainGrid = got[2]
	for p: RockCut.Profile in _caps(fms):
		for s: RockRim.Slab in p.cap.slabs:
			var c: Vector2 = ConvexSolid.centroid(s.uw)
			var at: Vector2 = p.cap.xz(p, c.x, c.y)
			var i: int = clampi(roundi(c.x / p.step_m), 0, p.size() - 1)
			var rim: float = p.base[i] + p.top[i]
			var n: float = g.sample(at.x, at.y)
			# Behind the wall: further from the chasm's middle than the face's top.
			expect(absf(at.y) > 55.0, "slab %d lies behind the rim (z %.0f)" % [s.id, at.y])
			if p.w[i] > 0.9:  # (where the rock tapers out at an open end, so does the rim)
				expect(absf(s.top - rim) < 12.0, "slab %d top %.1f is near the rim's %.1f" % [s.id, s.top, rim])
			expect(s.top <= maxf(n, rim) + RockRim.STAND_M + 0.01, "slab %d stands no higher than allowed" % s.id)
			expect(s.top - RockRim.SIDE_M < field.height_at(at.x, at.y, n), "slab %d reaches down into the silt" % s.id)


func test_the_silt_is_cleared_to_the_slabs_that_show() -> void:
	var got: Array = _cut()
	var fms: Array[RockFormations.Formation] = got[0]
	var field: RockCut.Field = RockCut.Field.make(fms)
	var g: TerrainGrid = got[2]
	var shown: int = 0
	var buried: int = 0
	for p: RockCut.Profile in _caps(fms):
		for s: RockRim.Slab in p.cap.slabs:
			# Near the rim, where the rock runs on level (further back a slab goes under the silt, and at an open end
			# the rim tapers away).
			var i: int = clampi(roundi(ConvexSolid.centroid(s.uw).x / p.step_m), 0, p.size() - 1)
			if not s.shows or ConvexSolid.centroid(s.uw).y > 0.5 * p.cap.w_clear or p.w[i] < 0.9:
				continue
			shown += 1
			var c: Vector2 = ConvexSolid.centroid(s.uw)
			var at: Vector2 = p.cap.xz(p, c.x, c.y)
			var y: float = field.height_at(at.x, at.y, g.sample(at.x, at.y))
			if y > s.top + 0.05:
				buried += 1
	expect(shown > 4, "slabs that show near the rim: %d" % shown)
	expect_eq(buried, 0, "no slab that shows near the rim has silt over its middle")


func test_the_silt_behind_the_rim_is_not_dug_out() -> void:
	var got: Array = _cut()
	var fms: Array[RockFormations.Formation] = got[0]
	var field: RockCut.Field = RockCut.Field.make(fms)
	var g: TerrainGrid = got[2]
	var deepest: float = 0.0
	for x: float in range(-200, 201, 10):
		for z: float in [-220.0, -180.0, -140.0, -100.0, 100.0, 140.0, 180.0, 220.0]:
			var n: float = g.sample(x, z)
			deepest = maxf(deepest, n - field.height_at(x, z, n))
	expect(deepest <= RockRim.CLEAR_M + 1.0, "behind the rim the silt is cut at most about %.0f m: %.1f" % [
			RockRim.CLEAR_M, deepest])


func test_the_cap_is_the_same_each_time_and_off_when_asked() -> void:
	var a: Array[RockCut.Profile] = _caps(_cut()[0] as Array[RockFormations.Formation])
	var b: Array[RockCut.Profile] = _caps(_cut(RockFormationRules.new())[0] as Array[RockFormations.Formation])
	expect_eq(a.size(), b.size(), "as many caps")
	for k: int in mini(a.size(), b.size()):
		expect_eq(a[k].cap.slabs.size(), b[k].cap.slabs.size(), "as many slabs")
		var same: bool = true
		for t: int in mini(a[k].cap.slabs.size(), b[k].cap.slabs.size()):
			same = same and a[k].cap.slabs[t].uw == b[k].cap.slabs[t].uw and a[k].cap.slabs[t].top == b[k].cap.slabs[t].top
		expect(same, "and the same slabs")
	var rules: RockFormationRules = RockFormationRules.new()
	rules.rim_share = 0.0
	expect(_caps(_cut(rules)[0] as Array[RockFormations.Formation]).is_empty(), "no caps with the share at 0")


func test_the_cap_survives_the_codec() -> void:
	var p: RockCut.Profile = _caps(_cut()[0] as Array[RockFormations.Formation])[0]
	var back: Variant = TerrainOutputCodec._cut_from(TerrainOutputCodec._cut_to(p))
	expect(back is RockCut.Profile, "the profile decodes")
	if not back is RockCut.Profile:
		return
	var q: RockCut.Profile = back
	expect(q.cap != null, "with its cap")
	if q.cap == null:
		return
	expect_eq(q.cap.slabs.size(), p.cap.slabs.size(), "every slab")
	expect(q.cap.grid == p.cap.grid, "the silt grid is made again the same")
	expect_eq(q.cap.front, p.cap.front, "the front")


func test_a_stretch_carries_the_slabs_of_its_rim() -> void:
	var got: Array = _cut()
	var fms: Array[RockFormations.Formation] = got[0]
	var out: TerrainOutput = TerrainOutput.new()
	out.ok = true
	out.height = (got[1] as RockCut.Result).height
	out.formations = fms
	var p: RockCut.Profile = fms[0].cut
	var arrays: RockMesh.Arrays = RockMesh.Arrays.new()
	var ground: Callable = func(x: float, z: float) -> float: return out.height.sample(x, z)
	RockRim.mesh(p, p.cap, RockCarveStyle.preset(&"blend"), -INF, INF, ground, Vector3.ZERO, arrays)
	expect(not arrays.is_empty(), "the slabs make faces")
	expect(arrays.faces >= p.cap.slabs.size(), "at least a face a slab: %d" % arrays.faces)
	var s: RockFormationStream = RockFormationStream.new()
	s.rockfall = false
	s.collision_range = 0.0
	s.setup(out)
	var c: Vector2 = p.cap.xz(p, p.size() * p.step_m * 0.5, 20.0)
	s.update_focus([Vector3(c.x, -100.0, c.y)] as Array[Vector3])
	s.finish()
	var with_cap: int = 0
	for st: RockFormationStream.Stretch in s.stretches():
		with_cap += st.faces.size() if st.formation == 0 else 0
	p.cap = null
	s.setup(out)
	s.update_focus([Vector3(c.x, -100.0, c.y)] as Array[Vector3])
	s.finish()
	var without: int = 0
	for st: RockFormationStream.Stretch in s.stretches():
		without += st.faces.size() if st.formation == 0 else 0
	s.free()
	_got = []
	expect(with_cap > without, "the stretches carry the slabs: %d triangles against %d" % [with_cap / 3, without / 3])
