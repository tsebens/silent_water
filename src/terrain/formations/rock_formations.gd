class_name RockFormations
extends RefCounted
## The formations stage, first step (M36.1, #2409): finds the cliff faces that will carry a carved rock formation
## and frames each one. Ported from step 0 of the offline prototype, `tools/cliff_spike/cliff4.py` (#2302).
##
## 1. **Steep ground.** Cells of the 10 m grid steeper than [member RockFormationRules.steep_deg], less the ground near a
##    chasm when [member RockFormationRules.chasm_walls] is off, a seamount's flank (later, once its look is settled)
##    and a placed site's pad.
##    Patches of fewer than [member RockFormationRules.min_cells] cells are dropped.
## 2. **Guide.** The contour through the middle of the steep band, where the middle is the mean height of the steep
##    ground within [member RockFormationRules.level_radius_m], so a long wall whose height changes along it stays one
##    line. Marching squares over the quads that touch steep ground; each chain of segments is a guide, open or closed
##    (a ring round a plateau). The prototype took one contour level per hand-drawn rectangle instead.
## 3. **Smooth and frame.** Resampled, smoothed by [member RockFormationRules.guide_smooth_m] and resampled every
##    [member RockFormationRules.guide_step_m]. Each sample has a unit tangent (along, u) and normal (out of the face,
##    v: downslope).
## 4. **Band.** On lines out along the normal, every [member RockFormationRules.band_step_m], the steep band through
##    the guide: its top and foot heights and how far out the foot is, smoothed along the guide. A guide shorter than
##    [member RockFormationRules.min_length_m] (or a ring smaller than [member RockFormationRules.min_ring_radius_m])
##    or with a median drop under [member RockFormationRules.min_drop_m] is not kept.
##
## Static and deterministic: the same inputs give the same formations in the same order, each with its own sub-seed.
## Nothing here changes the terrain; the seabed cut is M36.3.

const _SEED_SALT: int = 0x524f434b  # "ROCK"
## Spacing of the samples on a line out from the guide when measuring the band, metres.
const BAND_V_STEP_M: float = 1.0
## Spacing the raw contour is resampled to before smoothing, metres.
const SMOOTH_STEP_M: float = 2.0
## How far either side of the guide the downslope test looks, metres.
const ORIENT_PROBE_M: float = 4.0


## One formation: a guide along a cliff face and the face's foot and top along it. All arrays have one entry per guide
## sample. World x, z in the guide's Vector2s; heights are world y.
class Formation:
	extends RefCounted
	## Order in the stage's output, from 0.
	var index: int = 0
	## The formation's own seed, from the terrain seed and its index.
	var seed_value: int = 0
	## &"cliff", or &"chasm" for a wall most of whose guide lies near a chasm or tributary (M36.7).
	var kind: StringName = &"cliff"
	## A ring with no ends (the last sample joins the first).
	var closed: bool = false
	## Spacing of the samples along the guide, metres.
	var step_m: float = 1.0
	var line: PackedVector2Array = PackedVector2Array()
	## Unit, along the guide.
	var tangent: PackedVector2Array = PackedVector2Array()
	## Unit, out of the face (downslope).
	var normal: PackedVector2Array = PackedVector2Array()
	## Height of the face's top and foot.
	var top: PackedFloat32Array = PackedFloat32Array()
	var foot: PackedFloat32Array = PackedFloat32Array()
	## How far out along the normal the foot is, metres (negative: behind the guide).
	var foot_v: PackedFloat32Array = PackedFloat32Array()
	## The seabed cut back to the rock (M36.3), set by the cut stage; null before it.
	var cut: RockCut.Profile = null

	func size() -> int:
		return line.size()

	func length_m() -> float:
		return step_m * (line.size() if closed else maxi(line.size() - 1, 0))

	## Top less foot at sample i.
	func drop(i: int) -> float:
		return top[i] - foot[i]

	func median_drop() -> float:
		var d: Array[float] = []
		for i: int in line.size():
			d.append(drop(i))
		d.sort()
		return d[d.size() / 2] if not d.is_empty() else 0.0

	## The world point u metres along the guide (from its first sample) and v out from it.
	func point(u: float, v: float) -> Vector2:
		var n: int = line.size()
		var f: float = u / step_m
		var i0: int
		var i1: int
		var a: float
		if closed:
			f = fposmod(f, float(n))
			i0 = int(f) % n
			i1 = (i0 + 1) % n
			a = f - floor(f)
		else:
			f = clampf(f, 0.0, n - 1.0)
			i0 = mini(int(f), n - 2)
			i1 = i0 + 1
			a = f - i0
		var p: Vector2 = line[i0].lerp(line[i1], a)
		var nn: Vector2 = normal[i0].lerp(normal[i1], a).normalized()
		return p + nn * v

	## Every k-th sample, k times as far apart. Not the cut.
	func decimated(k: int) -> Formation:
		if k <= 1:
			return self
		var f: Formation = Formation.new()
		f.index = index
		f.seed_value = seed_value
		f.kind = kind
		f.closed = closed
		var n: int = line.size()
		var idx: PackedInt32Array = PackedInt32Array()
		for i: int in range(0, n, k):
			idx.append(i)
		if closed:
			# A ring keeps whole steps round: k must divide the count for the spacing to stay even; near enough if not.
			f.step_m = length_m() / idx.size()
		else:
			f.step_m = step_m * k  # (the last k - 1 samples go, so the spacing stays even)
		for i: int in idx:
			f.line.append(line[i])
			f.tangent.append(tangent[i])
			f.normal.append(normal[i])
			f.top.append(top[i])
			f.foot.append(foot[i])
			f.foot_v.append(foot_v[i])
		return f

	## The guide's extent in plan, grown by `margin` metres.
	func bounds(margin: float = 0.0) -> Rect2:
		var r: Rect2 = Rect2(line[0], Vector2.ZERO)
		for p: Vector2 in line:
			r = r.expand(p)
		return r.grow(margin)


class Result:
	extends RefCounted
	var formations: Array[Formation] = []
	var log: PackedStringArray = PackedStringArray()


## The formation's sub-seed for a terrain seed.
static func sub_seed(seed_value: int, index: int) -> int:
	return hash([seed_value ^ _SEED_SALT, index])


## [param forms] are the landforms (for the seamounts), [param fields] the feature fields (for &"chasm", which may be
## absent), [param placements] the placed sites by id ([TerrainPlacement.Placed]).
static func find(height: TerrainGrid, forms: Array[TerrainLandforms.Form], fields: Dictionary, placements: Dictionary,
		rules: RockFormationRules, seed_value: int) -> Result:
	var res: Result = Result.new()
	if rules == null or not rules.enabled or height == null:
		res.log.append("formations: off")
		return res
	var t0: int = Time.get_ticks_msec()
	var mask: PackedByteArray = steep_mask(height, forms, fields, placements, rules)
	var defined: PackedByteArray = PackedByteArray()
	var f: PackedFloat32Array = level_field(height, mask, rules, defined)
	var chains: Array[Dictionary] = contour_chains(height, f, defined, mask)
	var dropped_short: int = 0
	var dropped_low: int = 0
	for ch: Dictionary in chains:
		var fm: Formation = _frame(height, ch["points"] as PackedVector2Array, ch["closed"] as bool, rules)
		if fm == null or fm.length_m() < rules.min_length_m or (fm.closed and ring_radius(fm) < rules.min_ring_radius_m):
			dropped_short += 1
			continue
		_measure_band(height, fm, rules)
		if fm.median_drop() < rules.min_drop_m:
			dropped_low += 1
			continue
		fm.kind = _kind(fm, fields.get(&"chasm") as TerrainGrid, rules)
		fm.index = res.formations.size()
		fm.seed_value = sub_seed(seed_value, fm.index)
		res.formations.append(fm)
	var total_m: float = 0.0
	var n_chasm: int = 0
	for fm: Formation in res.formations:
		total_m += fm.length_m()
		n_chasm += 1 if fm.kind == &"chasm" else 0
	res.log.append("formations: %d cliffs and %d chasm walls, %.0f m of face (%d guides too short, %d too low), %d ms" % [
			res.formations.size() - n_chasm, n_chasm, total_m, dropped_short, dropped_low, Time.get_ticks_msec() - t0])
	return res


## A ring's size: twice its area over its length (a circle's radius).
static func ring_radius(fm: Formation) -> float:
	var a: float = absf(ConvexSolid.signed_area(fm.line))
	return 2.0 * a / maxf(fm.length_m(), 1.0e-6)


## &"chasm" where most of the guide lies within [member RockFormationRules.chasm_clear_m] of a chasm or tributary
## footprint, else &"cliff".
static func _kind(fm: Formation, chasm: TerrainGrid, rules: RockFormationRules) -> StringName:
	if chasm == null or fm.size() == 0:
		return &"cliff"
	var near: int = 0
	for p: Vector2 in fm.line:
		if chasm.sample(p.x, p.y) < rules.chasm_clear_m:
			near += 1
	return &"chasm" if near * 2 > fm.size() else &"cliff"


## 1 on each cell that can carry a formation: steep, clear of chasms, seamounts and pads, in a large enough patch.
static func steep_mask(height: TerrainGrid, forms: Array[TerrainLandforms.Form], fields: Dictionary,
		placements: Dictionary, rules: RockFormationRules) -> PackedByteArray:
	var nx: int = height.nx
	var nz: int = height.nz
	var c: float = height.cell_m
	var mask: PackedByteArray = PackedByteArray()
	mask.resize(nx * nz)
	var tan_steep: float = tan(deg_to_rad(rules.steep_deg))
	var chasm: TerrainGrid = fields.get(&"chasm") as TerrainGrid
	var clears: Array[Vector3] = []  # x, z, radius
	for fm: TerrainLandforms.Form in forms:
		if fm.kind == &"seamount" and not fm.pts.is_empty():
			clears.append(Vector3(fm.pts[0].x, fm.pts[0].y, fm.size * (1.0 + rules.seamount_clear_frac)))
	for id: Variant in placements:
		var pl: TerrainPlacement.Placed = placements[id] as TerrainPlacement.Placed
		clears.append(Vector3(pl.x, pl.z, pl.footprint_m + rules.pad_clear_m))
	for j: int in nz:
		for i: int in nx:
			var gx: float = (height.get_cell(mini(i + 1, nx - 1), j) - height.get_cell(maxi(i - 1, 0), j)) \
					/ (c * (mini(i + 1, nx - 1) - maxi(i - 1, 0)))
			var gz: float = (height.get_cell(i, mini(j + 1, nz - 1)) - height.get_cell(i, maxi(j - 1, 0))) \
					/ (c * (mini(j + 1, nz - 1) - maxi(j - 1, 0)))
			if Vector2(gx, gz).length() <= tan_steep:
				continue
			if chasm != null and not rules.chasm_walls and chasm.get_cell(i, j) < rules.chasm_clear_m:
				continue
			var w: Vector2 = height.cell_to_world(i, j)
			var clear: bool = true
			for cl: Vector3 in clears:
				if w.distance_squared_to(Vector2(cl.x, cl.y)) < cl.z * cl.z:
					clear = false
					break
			if clear:
				mask[j * nx + i] = 1
	_drop_small(mask, nx, nz, rules.min_cells)
	return mask


## Clears 8-connected patches of `mask` with fewer than `min_cells` cells.
static func _drop_small(mask: PackedByteArray, nx: int, nz: int, min_cells: int) -> void:
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(mask.size())
	for start: int in mask.size():
		if mask[start] == 0 or seen[start] == 1:
			continue
		var patch: PackedInt32Array = PackedInt32Array([start])
		seen[start] = 1
		var k: int = 0
		while k < patch.size():
			var c: int = patch[k]
			k += 1
			var ci: int = c % nx
			var cj: int = c / nx
			for dj: int in [-1, 0, 1]:
				for di: int in [-1, 0, 1]:
					var i: int = ci + di
					var j: int = cj + dj
					if i < 0 or j < 0 or i >= nx or j >= nz:
						continue
					var n: int = j * nx + i
					if mask[n] == 1 and seen[n] == 0:
						seen[n] = 1
						patch.append(n)
		if patch.size() < min_cells:
			for c: int in patch:
				mask[c] = 0


## Height less the steep band's local middle (the mean height of the masked cells within
## [member RockFormationRules.level_radius_m]). `defined` is filled with 1 where that mean exists.
static func level_field(height: TerrainGrid, mask: PackedByteArray, rules: RockFormationRules,
		defined: PackedByteArray) -> PackedFloat32Array:
	var n: int = height.nx * height.nz
	var num: PackedFloat32Array = PackedFloat32Array()
	var den: PackedFloat32Array = PackedFloat32Array()
	num.resize(n)
	den.resize(n)
	for k: int in n:
		if mask[k] == 1:
			num[k] = height.data[k]
			den[k] = 1.0
	var r: int = maxi(1, roundi(rules.level_radius_m / height.cell_m))
	num = BoxBlur.blur(num, height.nx, height.nz, r)
	den = BoxBlur.blur(den, height.nx, height.nz, r)
	var f: PackedFloat32Array = PackedFloat32Array()
	f.resize(n)
	defined.resize(n)
	for k: int in n:
		if den[k] > 1.0e-6:
			f[k] = height.data[k] - num[k] / den[k]
			defined[k] = 1
	return f


## The zero contour of `f` over the quads whose four corners are defined and at least one is masked, chained into
## lines. Each entry is {points: PackedVector2Array (world x, z), closed: bool}, in scan order.
static func contour_chains(height: TerrainGrid, f: PackedFloat32Array, defined: PackedByteArray,
		mask: PackedByteArray) -> Array[Dictionary]:
	var nx: int = height.nx
	var nz: int = height.nz
	var pos: Dictionary = {}  # edge id -> Vector2
	var adj: Dictionary = {}  # edge id -> PackedInt64Array of linked edge ids
	for j: int in nz - 1:
		for i: int in nx - 1:
			var c: PackedInt32Array = PackedInt32Array([j * nx + i, j * nx + i + 1, (j + 1) * nx + i + 1, (j + 1) * nx + i])
			if defined[c[0]] == 0 or defined[c[1]] == 0 or defined[c[2]] == 0 or defined[c[3]] == 0:
				continue
			if mask[c[0]] + mask[c[1]] + mask[c[2]] + mask[c[3]] == 0:
				continue
			# Edges: 0 bottom (c0-c1), 1 right (c1-c2), 2 top (c3-c2), 3 left (c0-c3).
			var ends: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 2), Vector2i(3, 2), Vector2i(0, 3)]
			var ids: PackedInt64Array = PackedInt64Array([2 * c[0], 2 * c[1] + 1, 2 * c[3], 2 * c[0] + 1])
			var crossed: PackedInt32Array = PackedInt32Array()
			for e: int in 4:
				var fa: float = f[c[ends[e].x]]
				var fb: float = f[c[ends[e].y]]
				if (fa < 0.0) != (fb < 0.0):
					crossed.append(e)
					if not pos.has(ids[e]):
						var pa: Vector2 = height.cell_to_world(c[ends[e].x] % nx, c[ends[e].x] / nx)
						var pb: Vector2 = height.cell_to_world(c[ends[e].y] % nx, c[ends[e].y] / nx)
						pos[ids[e]] = pa.lerp(pb, fa / (fa - fb))
			var pairs: Array[Vector2i] = []
			if crossed.size() == 2:
				pairs.append(Vector2i(crossed[0], crossed[1]))
			elif crossed.size() == 4:
				var centre: float = (f[c[0]] + f[c[1]] + f[c[2]] + f[c[3]]) / 4.0
				if (centre < 0.0) == (f[c[0]] < 0.0):
					pairs.append(Vector2i(0, 1))
					pairs.append(Vector2i(2, 3))
				else:
					pairs.append(Vector2i(0, 3))
					pairs.append(Vector2i(1, 2))
			for p: Vector2i in pairs:
				_link(adj, ids[p.x], ids[p.y])
				_link(adj, ids[p.y], ids[p.x])
	var keys: Array = adj.keys()
	keys.sort()
	var used: Dictionary = {}
	var out: Array[Dictionary] = []
	# Open chains first, from an end; then the loops that are left.
	for pass_open: bool in [true, false]:
		for k: Variant in keys:
			if used.has(k):
				continue
			var deg: int = (adj[k] as PackedInt64Array).size()
			if pass_open and deg != 1:
				continue
			var pts: PackedVector2Array = PackedVector2Array()
			var prev: int = -1
			var cur: int = k as int
			var closed: bool = false
			while true:
				used[cur] = true
				pts.append(pos[cur] as Vector2)
				var nxt: int = -1
				for m: int in adj[cur] as PackedInt64Array:
					if m != prev and not used.has(m):
						nxt = m
						break
				if nxt == -1:
					closed = not pass_open and (adj[cur] as PackedInt64Array).has(k as int) and pts.size() > 2
					break
				prev = cur
				cur = nxt
			out.append({"points": pts, "closed": closed})
	return out


static func _link(adj: Dictionary, a: int, b: int) -> void:
	if not adj.has(a):
		adj[a] = PackedInt64Array()
	var l: PackedInt64Array = adj[a] as PackedInt64Array
	if not l.has(b):
		l.append(b)
		adj[a] = l


## A guide from a raw contour chain: resampled, smoothed, resampled at the guide step, framed and turned so the
## normal points downslope. Null if the chain is too short to resample.
static func _frame(height: TerrainGrid, raw: PackedVector2Array, closed: bool, rules: RockFormationRules) -> Formation:
	if raw.size() < 2:
		return null
	var p: PackedVector2Array = resample(raw, closed, SMOOTH_STEP_M)
	if p.size() < 3:
		return null
	p = smooth(p, closed, rules.guide_smooth_m / SMOOTH_STEP_M)
	p = uncurl(p, closed, int(rules.max_curl_m / SMOOTH_STEP_M))
	p = resample(p, closed, rules.guide_step_m)
	if p.size() < 3:
		return null
	var fm: Formation = Formation.new()
	fm.closed = closed
	fm.step_m = rules.guide_step_m
	if closed:
		fm.step_m = _length(p, true) / p.size()
	fm.line = p
	_set_frames(fm)
	# Out of the face is downslope: if the ground rises along the normal, run the guide the other way.
	var rise: float = 0.0
	var every: int = maxi(1, p.size() / 40)
	for i: int in range(0, p.size(), every):
		var a: Vector2 = p[i] + fm.normal[i] * ORIENT_PROBE_M
		var b: Vector2 = p[i] - fm.normal[i] * ORIENT_PROBE_M
		rise += height.sample(a.x, a.y) - height.sample(b.x, b.y)
	if rise > 0.0:
		p.reverse()
		fm.line = p
		_set_frames(fm)
	return fm


static func _set_frames(fm: Formation) -> void:
	var n: int = fm.line.size()
	fm.tangent.resize(n)
	fm.normal.resize(n)
	for i: int in n:
		var a: Vector2
		var b: Vector2
		if fm.closed:
			a = fm.line[(i - 1 + n) % n]
			b = fm.line[(i + 1) % n]
		else:
			a = fm.line[maxi(i - 1, 0)]
			b = fm.line[mini(i + 1, n - 1)]
		var t: Vector2 = (b - a).normalized()
		fm.tangent[i] = t
		fm.normal[i] = Vector2(t.y, -t.x)


## The steep band on lines out from the guide: top, foot and how far out the foot is, every
## [member RockFormationRules.band_step_m], smoothed and interpolated to every sample.
static func _measure_band(height: TerrainGrid, fm: Formation, rules: RockFormationRules) -> void:
	var n: int = fm.line.size()
	var every: int = maxi(1, roundi(rules.band_step_m / fm.step_m))
	var at: PackedInt32Array = PackedInt32Array()
	for i: int in range(0, n, every):
		at.append(i)
	if not fm.closed and at[at.size() - 1] != n - 1:
		at.append(n - 1)
	var reach_n: int = maxi(1, int(rules.band_reach_m / BAND_V_STEP_M))
	var lim: float = tan(deg_to_rad(rules.band_deg)) * BAND_V_STEP_M
	var gap_out: int = maxi(1, roundi(rules.band_gap_m / BAND_V_STEP_M))
	var gap_back: int = maxi(1, roundi(rules.band_gap_m * 0.5 / BAND_V_STEP_M))
	var foot_pad: int = maxi(1, roundi(1.5 / BAND_V_STEP_M))
	var top_s: PackedFloat32Array = PackedFloat32Array()
	var foot_s: PackedFloat32Array = PackedFloat32Array()
	var fv_s: PackedFloat32Array = PackedFloat32Array()
	var r: PackedFloat32Array = PackedFloat32Array()
	r.resize(2 * reach_n + 1)
	for i: int in at:
		var p: Vector2 = fm.line[i]
		var nn: Vector2 = fm.normal[i]
		for m: int in r.size():
			var q: Vector2 = p + nn * ((m - reach_n) * BAND_V_STEP_M)
			r[m] = height.sample(q.x, q.y)
		var steep: PackedInt32Array = PackedInt32Array()
		for m: int in r.size() - 1:
			if r[m] - r[m + 1] > lim:
				steep.append(m)
		if steep.is_empty():
			top_s.append(r[reach_n])
			foot_s.append(r[reach_n])
			fv_s.append(0.0)
			continue
		var best: int = steep[0]
		for m: int in steep:
			if absi(m - reach_n) < absi(best - reach_n):
				best = m
		var a: int = best
		var b: int = best
		for m: int in steep:
			if m <= b:
				continue
			if m - b > gap_out:
				break
			b = m
		for k: int in range(steep.size() - 1, -1, -1):
			var m: int = steep[k]
			if m >= a:
				continue
			if a - m > gap_back:
				break
			a = m
		var bb: int = mini(b + foot_pad, r.size() - 1)
		top_s.append(r[maxi(a - 1, 0)])
		foot_s.append(r[bb])
		fv_s.append((bb - reach_n) * BAND_V_STEP_M)
	var sig: float = rules.band_smooth_m / (every * fm.step_m)
	top_s = smooth_values(top_s, fm.closed, sig)
	foot_s = smooth_values(foot_s, fm.closed, sig)
	fv_s = smooth_values(fv_s, fm.closed, sig)
	fm.top = _spread(top_s, at, n, fm.closed)
	fm.foot = _spread(foot_s, at, n, fm.closed)
	fm.foot_v = _spread(fv_s, at, n, fm.closed)


## Values at sample indices `at` (ascending), linearly interpolated to all `n` samples.
static func _spread(vals: PackedFloat32Array, at: PackedInt32Array, n: int, closed: bool) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var m: int = at.size()
	for k: int in m:
		var i0: int = at[k]
		var i1: int
		var v1: float
		if k + 1 < m:
			i1 = at[k + 1]
			v1 = vals[k + 1]
		elif closed:
			i1 = n + at[0]
			v1 = vals[0]
		else:
			out[i0] = vals[k]
			continue
		for i: int in range(i0, i1):
			out[i % n] = lerpf(vals[k], v1, float(i - i0) / float(i1 - i0))
	return out


## The polyline with every loop of at most `max_span` segments that it makes by crossing itself cut out: the points
## between the two crossing segments go and the crossing point takes their place. Segments are binned on a grid
## so the test is near linear in the number of points.
static func uncurl(pts: PackedVector2Array, closed: bool, max_span: int) -> PackedVector2Array:
	var p: PackedVector2Array = pts
	if max_span < 3:
		return p
	for _pass: int in 8:
		var n: int = p.size()
		var segs: int = n if closed else n - 1
		if segs < 4:
			return p
		var bin_m: float = 0.0
		for i: int in segs:
			bin_m = maxf(bin_m, p[i].distance_to(p[(i + 1) % n]))
		bin_m = maxf(bin_m, 0.5)
		var bins: Dictionary = {}
		for i: int in segs:
			var a: Vector2 = p[i]
			var b: Vector2 = p[(i + 1) % n]
			var lo: Vector2i = Vector2i(floori(minf(a.x, b.x) / bin_m), floori(minf(a.y, b.y) / bin_m))
			var hi: Vector2i = Vector2i(floori(maxf(a.x, b.x) / bin_m), floori(maxf(a.y, b.y) / bin_m))
			for bx: int in range(lo.x, hi.x + 1):
				for bz: int in range(lo.y, hi.y + 1):
					var key: Vector2i = Vector2i(bx, bz)
					if not bins.has(key):
						bins[key] = PackedInt32Array()
					var l: PackedInt32Array = bins[key] as PackedInt32Array
					l.append(i)
					bins[key] = l
		var cut: Vector3i = Vector3i(-1, -1, 0)  # first segment, second segment, found
		var at: Vector2 = Vector2.ZERO
		for key: Vector2i in bins:
			for i: int in bins[key] as PackedInt32Array:
				for j: int in bins[key] as PackedInt32Array:
					var span: int = j - i
					if closed:
						span = mini(posmod(j - i, segs), posmod(i - j, segs))
					if j <= i or span < 2 or span > max_span:
						continue
					var hit: Variant = Geometry2D.segment_intersects_segment(p[i], p[(i + 1) % n], p[j], p[(j + 1) % n])
					if hit != null and (cut.z == 0 or i < cut.x):
						cut = Vector3i(i, j, 1)
						at = hit as Vector2
		if cut.z == 0:
			return p
		var out: PackedVector2Array = PackedVector2Array()
		var i0: int = cut.x
		var j0: int = cut.y
		if not closed or j0 - i0 <= max_span:
			for k: int in i0 + 1:
				out.append(p[k])
			out.append(at)
			for k: int in range(j0 + 1, n):
				out.append(p[k])
		else:
			# The loop runs the other way round a ring, through the seam: keep i0 + 1 .. j0.
			out.append(at)
			for k: int in range(i0 + 1, j0 + 1):
				out.append(p[k])
		p = out
	return p


## A polyline resampled at an even spacing: `step` for an open line (its first point kept, the last within a step
## of the end), the nearest even division of the loop for a closed one.
static func resample(pts: PackedVector2Array, closed: bool, step: float) -> PackedVector2Array:
	var l: PackedVector2Array = pts.duplicate()
	if closed:
		l.append(pts[0])
	var d: PackedFloat32Array = PackedFloat32Array([0.0])
	for i: int in range(1, l.size()):
		d.append(d[i - 1] + l[i].distance_to(l[i - 1]))
	var total: float = d[d.size() - 1]
	var out: PackedVector2Array = PackedVector2Array()
	if total < step:
		return out
	var n: int = int(total / step)
	var spacing: float = total / n if closed else step
	var count: int = n if closed else n + 1
	var seg: int = 0
	for k: int in count:
		var a: float = k * spacing
		while seg < d.size() - 2 and d[seg + 1] < a:
			seg += 1
		var span: float = d[seg + 1] - d[seg]
		var t: float = (a - d[seg]) / span if span > 1.0e-9 else 0.0
		out.append(l[seg].lerp(l[seg + 1], clampf(t, 0.0, 1.0)))
	return out


## Gaussian smoothing of a polyline, `sigma` in samples; the ends are held for an open line, wrapped for a loop.
static func smooth(pts: PackedVector2Array, closed: bool, sigma: float) -> PackedVector2Array:
	var xs: PackedFloat32Array = PackedFloat32Array()
	var zs: PackedFloat32Array = PackedFloat32Array()
	for p: Vector2 in pts:
		xs.append(p.x)
		zs.append(p.y)
	xs = smooth_values(xs, closed, sigma)
	zs = smooth_values(zs, closed, sigma)
	var out: PackedVector2Array = PackedVector2Array()
	for i: int in pts.size():
		out.append(Vector2(xs[i], zs[i]))
	return out


## Gaussian smoothing of a run of values, `sigma` in samples; edge-clamped, or wrapped for a loop.
static func smooth_values(v: PackedFloat32Array, closed: bool, sigma: float) -> PackedFloat32Array:
	var n: int = v.size()
	if sigma < 0.3 or n < 2:
		return v.duplicate()
	var half: int = maxi(1, int(3.0 * sigma))
	var w: PackedFloat32Array = PackedFloat32Array()
	var wsum: float = 0.0
	for k: int in range(-half, half + 1):
		var x: float = exp(-0.5 * (k / sigma) * (k / sigma))
		w.append(x)
		wsum += x
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var s: float = 0.0
		for k: int in range(-half, half + 1):
			var j: int = i + k
			j = posmod(j, n) if closed else clampi(j, 0, n - 1)
			s += v[j] * w[k + half]
		out[i] = s / wsum
	return out


static func _length(pts: PackedVector2Array, closed: bool) -> float:
	var s: float = 0.0
	for i: int in range(1, pts.size()):
		s += pts[i].distance_to(pts[i - 1])
	if closed and pts.size() > 1:
		s += pts[0].distance_to(pts[pts.size() - 1])
	return s
