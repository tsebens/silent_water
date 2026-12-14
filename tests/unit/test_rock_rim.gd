extends TestCase
## RockRim (M36.7, #2415; #2470): the rim cap of a few very large overlapping plates behind the top of a wall, and the
## silt cleared to it.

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


func test_the_plates_stack_set_back_as_they_rise() -> void:
	# The cap is a stack of overlapping plates, not a tiling (#2470): level by level over the lowest beside it, a plate's
	# front lies further back from the face (on average: cracks break plates into pieces whose fronts lie further back),
	# and plates overlap.
	var bed: float = RockFormationRules.new().rim_bed_m
	var front_sum: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0])
	var count: PackedInt32Array = PackedInt32Array([0, 0, 0])
	var overlaps: int = 0
	for p: RockCut.Profile in _caps(_cut()[0] as Array[RockFormations.Formation]):
		var slabs: Array[RockRim.Slab] = p.cap.slabs
		for a: RockRim.Slab in slabs:
			var ba: Vector4 = ConvexSolid.box(a.uw)
			var low: float = a.top
			for b: RockRim.Slab in slabs:
				var bb: Vector4 = ConvexSolid.box(b.uw)
				if b == a or bb.x >= ba.y or ba.x >= bb.y:  # not side by side along the wall
					continue
				low = minf(low, b.top)
				if bb.z < ba.w and ba.z < bb.w and b.top > a.top + 0.5 * bed:
					overlaps += 1
			var lv: int = clampi(roundi((a.top - low) / bed), 0, 2)
			front_sum[lv] += ba.z
			count[lv] += 1
	var mean: PackedFloat32Array = PackedFloat32Array()
	for lv: int in 3:
		mean.append(front_sum[lv] / maxf(count[lv], 1.0))
	print("  plates by level: %s; fronts on average %s m back; %d overlapping pairs" % [count, mean, overlaps])
	expect(count[1] > 0, "some plates lie a bed over others")
	expect(mean[1] > mean[0] + 1.0, "a level up, plates are set further back: %.1f m against %.1f m" % [mean[1], mean[0]])
	if count[2] > 0:
		expect(mean[2] > mean[1], "and further again a level higher: %.1f m against %.1f m" % [mean[2], mean[1]])
	expect(overlaps > 0, "plates overlap the ones under them")


func test_every_cliff_takes_a_cap_unless_asked_not_to() -> void:
	# An ordinary cliff (no chasm) takes the cap too (#2470), unless the rules keep it to chasm walls.
	var g: TerrainGrid = TerrainGrid.create(56, 48, CELL_M)
	for j: int in g.nz:
		for i: int in g.nx:
			var q: Vector2 = g.cell_to_world(i, j)
			g.data[g.index(i, j)] = -160.0 + 70.0 * smoothstep(40.0, -40.0, q.y + 15.0 * sin(q.x / 110.0))
	for on: bool in [true, false]:
		var rules: RockFormationRules = RockFormationRules.new()
		rules.rim_cliffs = on
		var found: RockFormations.Result = RockFormations.find(g, [], {}, {}, rules, 11)
		var res: RockCut.Result = RockCut.run(found.formations, g, rules)
		var caps: int = 0
		for k: int in found.formations.size():
			expect_eq(found.formations[k].kind, &"cliff", "an ordinary cliff")
			caps += 1 if res.profiles[k] != null and res.profiles[k].cap != null else 0
		expect(not found.formations.is_empty(), "a cliff is found")
		if on:
			expect(caps > 0, "the cliff takes a cap")
		else:
			expect_eq(caps, 0, "no cap with rim_cliffs off")


func test_a_little_small_rock_lies_on_the_plates() -> void:
	# Detritus on the cap (#2470): a few small rocks on the plates that show, far fewer and smaller than at the foot.
	var got: Array = _cut()
	var g: TerrainGrid = got[2]
	var res: RockCut.Result = got[1]
	for p: RockCut.Profile in _caps(got[0] as Array[RockFormations.Formation]):
		var fm: RockFormations.Formation = null
		for f: RockFormations.Formation in got[0] as Array[RockFormations.Formation]:
			if f.cut == p:
				fm = f
		var cs: RockCarve.Cells = RockCarve.cells(RockCarvePlan.build(fm, g, RockCarveStyle.preset(&"blend")))
		var top: Array[RockFall.Rock] = RockFall.place_top(cs, p)
		var foot: Array[RockFall.Rock] = RockFall.place(cs, func(x: float, z: float) -> float:
			return res.height.sample(x, z))
		var mean_top: float = 0.0
		var on: int = 0
		for r: RockFall.Rock in top:
			mean_top += r.size / top.size()
			expect(r.size <= RockFall.TOP_BIGGEST * p.cap.rim_w * 1.15 + 1.0e-6, "a small rock: %.2f m" % r.size)
			for s: RockRim.Slab in p.cap.slabs:
				if s.shows and absf(r.rest.y + RockFall.SINK * r.size - s.top) < 1.5:
					on += 1
					break
		var mean_foot: float = 0.0
		for r: RockFall.Rock in foot:
			mean_foot += r.size / maxf(foot.size(), 1.0)
		print("  top: %d rocks, %.2f m on average; foot: %d, %.2f m" % [top.size(), mean_top, foot.size(), mean_foot])
		expect(top.size() > 5, "some rocks lie on the plates")
		expect(on == top.size(), "each rests on a plate that shows: %d of %d" % [on, top.size()])
		expect(top.size() < 0.25 * foot.size(), "far fewer than at the foot")
		expect(mean_top < 0.75 * mean_foot, "and smaller")
