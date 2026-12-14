extends TestCase
## RockFall (M36.6, #2414): the prototype's rockfall at a formation's foot, sized by the same negative binomial law,
## settled on a pile grid without physics.

## The prototype (`tools/cliff_spike/cliff4.py`, blend style, seeds 3 to 6) on this wall, a 199 m stretch of it, gave
## 441 to 567 rocks (2.2 to 2.8 a metre), a median size of 1.6 to 1.9 m, 90% under 5.5 to 6.0 m and the largest 9.9 to
## 10.9 m. The port, on the same guide and seeds, gave 337 to 457 rocks, median 1.6 to 1.9 m, 90% under 5.7 to 6.7 m,
## largest 10.4 to 10.7 m (its face measures a little lower, and the volume goes with the height squared).
const PER_M: Vector2 = Vector2(1.5, 3.2)
const MEDIAN_M: Vector2 = Vector2(1.3, 2.3)
const P90_M: Vector2 = Vector2(4.5, 7.5)
const LARGEST_M: Vector2 = Vector2(8.0, 12.0)

## Rocks sit on the 0.5 m pile grid, so a resting point is within this of the ground at the rock's own place.
const LEVEL_M: float = 0.3
## The most a rock may hang clear of the dome model of what lies under it.
const GAP_M: float = 2.5

static var _grid: TerrainGrid = null
static var _cells: Dictionary = {}


## The prototype's test wall: a 60 m scarp winding along x, with a little roughness.
static func _wall() -> TerrainGrid:
	if _grid != null:
		return _grid
	var g: TerrainGrid = TerrainGrid.create(64, 64, 10.0)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			var sv: float = p.y - 40.0 * sin(p.x / 90.0)
			g.data[g.index(i, j)] = -100.0 - 60.0 * smoothstep(-10.0, 10.0, sv) + 4.0 * sin(p.x / 37.0 + p.y / 23.0)
	_grid = g
	return g


static func _cells_of(seed_value: int) -> RockCarve.Cells:
	if _cells.has(seed_value):
		return _cells[seed_value]
	var g: TerrainGrid = _wall()
	var found: RockFormations.Result = RockFormations.find(g, [], {}, {}, RockFormationRules.new(), seed_value)
	var plan: RockCarvePlan = RockCarvePlan.build(found.formations[0], g, RockCarveStyle.preset(&"blend"))
	var cs: RockCarve.Cells = RockCarve.cells(plan)
	_cells[seed_value] = cs
	return cs


static func _ground() -> Callable:
	var g: TerrainGrid = _wall()
	return func(x: float, z: float) -> float: return g.sample(x, z)


func test_the_size_draw_is_the_negative_binomial() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	for p: float in [0.5, 0.15, 0.05]:
		var n: int = 20000
		var s: float = 0.0
		var s2: float = 0.0
		for k: int in n:
			var x: float = RockFall.negative_binomial(rng, RockFall.R, p)
			s += x
			s2 += x * x
		var mean: float = s / n
		var variance: float = s2 / n - mean * mean
		var want_mean: float = RockFall.R * (1.0 - p) / p
		var want_var: float = want_mean / p
		expect_near(mean, want_mean, want_mean * 0.05 + 0.02, "mean at p = %.2f" % p)
		expect_near(variance, want_var, want_var * 0.12 + 0.05, "variance at p = %.2f" % p)


func test_counts_and_sizes_match_the_prototype() -> void:
	for sd: int in [3, 4, 5, 6]:
		var cs: RockCarve.Cells = _cells_of(sd)
		var rocks: Array[RockFall.Rock] = RockFall.place(cs, _ground())
		var sz: Array[float] = []
		for r: RockFall.Rock in rocks:
			sz.append(r.size)
		sz.sort()
		expect(sz.size() > 100, "seed %d sheds rock: %d" % [sd, sz.size()])
		if sz.size() <= 100:
			continue
		var per_m: float = sz.size() / cs.plan.length_m
		var median: float = sz[sz.size() / 2]
		var p90: float = sz[int(sz.size() * 0.9)]
		var largest: float = sz[-1]
		expect(per_m >= PER_M.x and per_m <= PER_M.y, "seed %d: %.2f rocks a metre" % [sd, per_m])
		expect(median >= MEDIAN_M.x and median <= MEDIAN_M.y, "seed %d: median %.2f m" % [sd, median])
		expect(p90 >= P90_M.x and p90 <= P90_M.y, "seed %d: 90%% under %.2f m" % [sd, p90])
		expect(largest >= LARGEST_M.x and largest <= LARGEST_M.y, "seed %d: largest %.2f m" % [sd, largest])
		var drop: float = RockCarvePlan._max(cs.plan.drop_u)
		expect(largest <= RockFall.BIGGEST * drop * 1.15 + 1.0e-3, "none larger than its share of the face")
		expect(sz[0] >= RockFall.UNIT_M * 0.85 - 1.0e-3, "none smaller than the unit")


func test_the_same_seed_drops_the_same_rocks() -> void:
	var a: Array[RockFall.Rock] = RockFall.place(_cells_of(3), _ground())
	var b: Array[RockFall.Rock] = RockFall.place(_cells_of(3), _ground())
	expect_eq(a.size(), b.size(), "as many")
	var same: bool = a.size() == b.size()
	for k: int in mini(a.size(), b.size()):
		same = same and a[k].rest == b[k].rest and a[k].size == b[k].size and a[k].basis == b[k].basis \
				and a[k].variant == b[k].variant
	expect(same, "rock for rock")


func test_rocks_rest_on_the_cut_seabed_in_front_of_the_face() -> void:
	var cs: RockCarve.Cells = _cells_of(4)
	var plan: RockCarvePlan = cs.plan
	var g: TerrainGrid = _wall()
	var rocks: Array[RockFall.Rock] = RockFall.place(cs, _ground())
	var on_ground: int = 0
	var below: int = 0
	var behind: int = 0
	var fc: RockFall.Face = RockFall.face(cs)
	for r: RockFall.Rock in rocks:
		var y: float = g.sample(r.rest.x, r.rest.z)
		var sunk: float = y - r.rest.y
		if sunk > RockFall.SINK * r.size + LEVEL_M:
			below += 1
		if absf(sunk - RockFall.SINK * r.size) < LEVEL_M:
			on_ground += 1
		var i: int = plan.iu(r.u)
		var vf: float = fc.vfront[i]
		var w: Vector2 = plan.xz(r.u, vf)
		var out: Vector2 = plan.formation.normal[i]
		if not is_nan(vf) and (Vector2(r.rest.x, r.rest.z) - w).dot(out) < -6.0:
			behind += 1
	expect_eq(below, 0, "none sunk deeper than its share")
	expect(on_ground > rocks.size() / 4, "many lie on the seabed itself: %d of %d" % [on_ground, rocks.size()])
	expect(behind < rocks.size() / 50, "they lie out in front of the face: %d behind" % behind)
	# The largest rocks land first, on the bare seabed.
	var biggest: RockFall.Rock = null
	for r: RockFall.Rock in rocks:
		if biggest == null or r.size > biggest.size:
			biggest = r
	var lo: float = INF
	var hi: float = -INF
	var half: float = biggest.size * RockFall.FOOTPRINT
	for a: int in 9:
		for b: int in 9:
			var y: float = g.sample(biggest.rest.x + lerpf(-half, half, a / 8.0), biggest.rest.z + lerpf(-half, half, b / 8.0))
			lo = minf(lo, y)
			hi = maxf(hi, y)
	var bottom: float = biggest.rest.y + RockFall.SINK * biggest.size
	expect(bottom >= lo - LEVEL_M and bottom <= hi + LEVEL_M, "the largest sits on the bare seabed under it: %.2f in [%.2f, %.2f]" % [bottom, lo, hi])


## Each rock rests on the seabed or on rocks dropped before it: taking a rock as a dome as wide as half its size and
## 0.85 of it high, none hangs more than [constant GAP_M] clear of what lies under its middle.
func test_rocks_rest_on_what_lies_under_them() -> void:
	for sd: int in [3, 5]:
		var g: TerrainGrid = _wall()
		var rocks: Array[RockFall.Rock] = RockFall.place(_cells_of(sd), _ground())
		var worst: float = 0.0
		var over_1m: int = 0
		for k: int in rocks.size():
			var r: RockFall.Rock = rocks[k]
			var top: float = g.sample(r.rest.x, r.rest.z)
			for q: int in k:
				var o: RockFall.Rock = rocks[q]
				var dh: float = Vector2(o.rest.x - r.rest.x, o.rest.z - r.rest.z).length()
				var rad: float = 0.5 * o.size + 0.25 * r.size
				if dh < rad:
					top = maxf(top, o.rest.y + 0.85 * o.size * sqrt(1.0 - (dh / rad) * (dh / rad)))
			var gap: float = r.rest.y - top
			worst = maxf(worst, gap)
			over_1m += 1 if gap > 1.0 else 0
		expect(worst < GAP_M, "seed %d: none hangs in the water (worst %.2f m)" % [sd, worst])
		expect(over_1m < rocks.size() / 100, "seed %d: few more than a metre clear: %d of %d" % [sd, over_1m, rocks.size()])


func test_more_rock_under_a_taller_face() -> void:
	var lo: float = 0.0
	var hi: float = 0.0
	var n_lo: int = 0
	var n_hi: int = 0
	for sd: int in [3, 4]:
		var cs: RockCarve.Cells = _cells_of(sd)
		var med: float = _median(cs.plan.drop_u)
		for r: RockFall.Rock in RockFall.place(cs, _ground()):
			if cs.plan.ip(r.u, cs.plan.drop_u) > med:
				hi += r.size
				n_hi += 1
			else:
				lo += r.size
				n_lo += 1
	expect(n_hi > 0 and n_lo > 0, "rock under both halves")
	if n_hi > 0 and n_lo > 0:
		expect(hi / n_hi > lo / n_lo, "larger under the taller half: %.2f against %.2f m" % [hi / n_hi, lo / n_lo])


static func _median(a: PackedFloat32Array) -> float:
	var s: PackedFloat32Array = a.duplicate()
	s.sort()
	return s[s.size() / 2]
