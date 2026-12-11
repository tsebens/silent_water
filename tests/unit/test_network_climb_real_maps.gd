extends TestCase
## Climb of the network's routed cables on generated maps, measured on the cable as it lies on the detail ground
## (the 2 m tiles the player sees), not on the 10 m macro grid the router plans on. The routed part is what the
## cost shapes: a gland lead is a short curve fixed by the gland. Also prints climb per km at each stage of a
## route (raw cell path, after shortcut and chaikin, draped), to find which stage adds climb.

const SEEDS: int = 3
## Total line length may rise by this factor against cost 0. It was 1.25 before the maps had shallows (#2311): with a
## shallow terrace in the map a line can save far more climb by going round (seed 4: 915 to 269 m/km for 1.42 times
## the length).
const MAX_LENGTH_RATIO: float = 1.5
## Sampling step along a cable when measuring (m).
const STEP_M: float = 1.0

static var _runs: Dictionary = {}


## Detail ground of one map: tiles built on demand and cached, sampled bilinear.
class Ground:
	extends RefCounted
	var out: TerrainOutput
	var preset: MapPreset
	var stations: StationList
	var rules: TerrainRules
	var ctx: TerrainDetailTile.Context
	var seed_value: int = 0
	var tiles: Dictionary = {}

	func height(x: float, z: float) -> float:
		var span: float = preset.tile_cells * preset.detail_cell_m
		var tx: int = clampi(int(floor((x + preset.width_m / 2.0) / span)), 0, TerrainDetailTile.tile_counts(preset).x - 1)
		var tz: int = clampi(int(floor((z + preset.length_m / 2.0) / span)), 0, TerrainDetailTile.tile_counts(preset).y - 1)
		var key: int = tz * 1000 + tx
		if not tiles.has(key):
			tiles[key] = TerrainDetailTile.build(out, stations, preset, rules, tx, tz, seed_value, ctx)
		var t: TerrainDetailTile.Tile = tiles[key]
		var fx: float = clampf((x - t.origin.x) / t.cell_m, 0.0, t.n - 1.001)
		var fz: float = clampf((z - t.origin.y) / t.cell_m, 0.0, t.n - 1.001)
		var i: int = int(fx)
		var j: int = int(fz)
		var u: float = fx - i
		var v: float = fz - j
		return lerpf(lerpf(t.get_height(i, j), t.get_height(i + 1, j), u),
				lerpf(t.get_height(i, j + 1), t.get_height(i + 1, j + 1), u), v)


func _preset() -> MapPreset:
	var preset: MapPreset = MapPreset.new()
	preset.width_m = 600.0
	preset.length_m = 1000.0
	return preset


func _stations() -> StationList:
	var stations: StationList = StationList.new()
	for i: int in 3:
		var e: StationEntry = StationEntry.new()
		e.id = StringName("s%d" % i)
		e.depth_band = Vector2(-500.0, -80.0)
		e.footprint_m = 30.0
		e.max_relief_m = 30.0
		stations.stations.append(e)
	return stations


func _rules() -> TerrainRules:
	var rules: TerrainRules = TerrainRules.new()
	rules.gate.min_station_share = 0.0
	rules.gate.min_spread = 0.2
	rules.gate.candidate_edge_margin_m = 80.0
	rules.gate.min_separation_m = 150.0
	return rules


## [param cost] below zero means the default tuning. Cached per (seed, cost).
func _run(seed_value: int, cost: float) -> Ground:
	var key: int = seed_value * 100000 + int(cost * 10.0)
	if _runs.has(key):
		return _runs[key]
	var tuning: NetworkTuning = NetworkTuning.new()
	if cost >= 0.0:
		tuning.height_change_cost = cost
	var g: Ground = Ground.new()
	g.preset = _preset()
	g.stations = _stations()
	g.rules = _rules()
	g.seed_value = seed_value
	g.out = TerrainGenerator.generate(g.preset, g.stations, g.rules, seed_value, tuning)
	if g.out.ok:
		g.ctx = TerrainDetailTile.prepare(g.out, g.stations, g.preset, g.rules)
	_runs[key] = g
	return g


## The first [param n] seeds from 1 that the generator accepts.
func _seeds(n: int) -> Array[int]:
	var found: Array[int] = []
	var sd: int = 1
	while found.size() < n and sd < 12:
		if _run(sd, -1.0).out.ok:
			found.append(sd)
		sd += 1
	return found


## [climb m, length m] of a plan-view path laid on the detail ground, sampled every STEP_M.
func _on_ground(g: Ground, plan: PackedVector2Array) -> Vector2:
	var climb: float = 0.0
	var length: float = 0.0
	var prev: float = g.height(plan[0].x, plan[0].y)
	for k: int in range(1, plan.size()):
		var a: Vector2 = plan[k - 1]
		var b: Vector2 = plan[k]
		var n: int = maxi(1, int(ceil(a.distance_to(b) / STEP_M)))
		for s: int in range(1, n + 1):
			var p: Vector2 = a.lerp(b, float(s) / n)
			var h: float = g.height(p.x, p.y)
			climb += absf(h - prev)
			prev = h
		length += a.distance_to(b)
	return Vector2(climb, length)


func _plan(pl: PackedVector3Array) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for p: Vector3 in pl:
		out.append(Vector2(p.x, p.z))
	return out


## The routes of every two-ended line of a run, as [method LineRouter.route_stages] dictionaries, routed between
## the gland exits the way [NetworkStage] does, with the tuning the run was made with.
func _stages(g: Ground, cost: float) -> Array[Dictionary]:
	var tuning: NetworkTuning = NetworkTuning.new()
	if cost >= 0.0:
		tuning.height_change_cost = cost
	var router: LineRouter = LineRouter.new(g.out.height, g.out.features.get(&"chasm") as TerrainGrid,
			g.out.features.get(&"cliff") as TerrainGrid, tuning)
	var rec: NetworkRecord = g.out.network
	var out: Array[Dictionary] = []
	for l: NetworkLine in rec.lines:
		if l.to_junction < 0:
			continue
		var ja: NetworkJunction = rec.junction(l.from_junction)
		var jb: NetworkJunction = rec.junction(l.to_junction)
		var a: Vector2 = NetworkStage.gland_exit_point(ja, ja.gland_ids[ja.line_ids.find(l.id)], tuning, l.gauge)
		var b: Vector2 = NetworkStage.gland_exit_point(jb, jb.gland_ids[jb.line_ids.find(l.id)], tuning, l.gauge)
		out.append(router.route_stages(a, b))
	return out


## Climb and length (m) of the routed polylines of a run on the detail ground, summed.
func _totals(g: Ground, cost: float) -> Vector2:
	var t: Vector2 = Vector2.ZERO
	for st: Dictionary in _stages(g, cost):
		t += _on_ground(g, _plan(st[&"polyline"]))
	return t


func _per_km(v: Vector2) -> float:
	return v.x / v.y * 1000.0


func test_default_cost_lowers_climb_on_detail_ground() -> void:
	var seeds: Array[int] = _seeds(SEEDS)
	expect_eq(seeds.size(), SEEDS, "fewer than %d viable seeds in 1..11" % SEEDS)
	var flat: Vector2 = Vector2.ZERO
	var tuned: Vector2 = Vector2.ZERO
	for sd: int in seeds:
		var g: Ground = _run(sd, -1.0)
		var a: Vector2 = _totals(g, 0.0)
		var b: Vector2 = _totals(g, -1.0)
		print("climb seed %d: cost 0 %.1f m/km over %.0f m, default %.1f m/km over %.0f m" % [sd, _per_km(a), a.y, _per_km(b), b.y])
		expect(b.y <= a.y * MAX_LENGTH_RATIO, "seed %d: length %f over %f" % [sd, b.y, a.y])
		flat += a
		tuned += b
	expect(_per_km(tuned) < _per_km(flat), "default climb %f/km not below cost 0 %f/km" % [_per_km(tuned), _per_km(flat)])


## Prints climb per km at each stage, summed over the routes of every seed, at cost 0 and at the default, so the
## stage that adds climb can be named.
func test_stage_climb_report() -> void:
	for cost: float in [0.0, -1.0]:
		var sums: Dictionary = {&"raw": Vector2.ZERO, &"taut": Vector2.ZERO, &"smooth": Vector2.ZERO, &"draped": Vector2.ZERO}
		var macro: Vector2 = Vector2.ZERO
		for sd: int in _seeds(SEEDS):
			var g: Ground = _run(sd, -1.0)
			for st: Dictionary in _stages(g, cost):
				for k: StringName in [&"raw", &"taut", &"smooth"]:
					sums[k] += _on_ground(g, st[k])
				var pl: PackedVector3Array = st[&"polyline"]
				sums[&"draped"] += _on_ground(g, _plan(pl))
				var m: float = 0.0
				for q: int in range(1, pl.size()):
					m += absf(pl[q].y - pl[q - 1].y)
				macro += Vector2(m, RouteSmoothing.length(pl))
		print("stage climb m/km (detail ground), cost %s: raw %.1f taut %.1f smooth %.1f draped %.1f | draped on macro grid %.1f" % [
				"default" if cost < 0.0 else str(cost), _per_km(sums[&"raw"]), _per_km(sums[&"taut"]),
				_per_km(sums[&"smooth"]), _per_km(sums[&"draped"]), _per_km(macro)])
		expect(sums[&"raw"].y > 0.0, "no routes measured")
