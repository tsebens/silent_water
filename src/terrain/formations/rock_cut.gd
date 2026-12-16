class_name RockCut
extends RefCounted
## The seabed cut back to a rock formation (M36.3, #2411): the ground is lowered so the carved rock stands on it, and
## nothing of the old slope shows in front of a block. The prototype's `Carved.y` (`tools/cliff_spike/cliff4.py`), made
## from the formation's profiles alone, so it is cheap enough to be a generator stage and needs no carve:
##
## - **In front of the wall** the floor lies at the face's foot, banked up to 2 m against the rock (the blocks run 4 m
##   below the foot, so they stand in the silt). It eases out past where the foot lay before.
## - **Under the rock** the ground is cut to the prototype's "never back under the slope" line, less a margin: no cell is
##   set back further than 1.25 m per metre above a fifth of the way up the band (plus 2 m), so the old slope never
##   shows in front of a set-back block. Deeper in, it is inside the rock.
## - **Behind the top's front** the silt banks steeply back up to the ground as it was.
## - Where the rock fades (an open end's taper, or no ground to hold it up) the cut fades with it.
##
## The cut only lowers the ground. Several formations (both walls of a chasm, say): each point takes the cut of the
## guide it is nearest to, blended over a few metres ([constant BLEND_M]), so a wall's cut in front of its foot never
## runs on up the far wall.

## How far behind the prototype's limit the cut stays, for the weathering that comes after the limit (weak beds,
## flutes, joint jitter) and the bend of the cut lines.
const MARGIN_M: float = 3.0
## The slope limit on a cell's set-back, per metre above a fifth of the way up the band, and its allowance.
const SETBACK_SLOPE: float = 1.25
const SETBACK_ALLOW_M: float = 2.0
## How steeply the silt banks back up behind the top's front, metres up per metre back.
const BANK: float = 2.5
## The silt against the foot of the face: this high at most, over this far out.
const APRON_M: float = 2.0
const APRON_REACH_M: float = 5.0
## The cut eases out over this far, starting this far beyond where the foot lay.
const EASE_M: float = 10.0
const EASE_PAST_FOOT_M: float = 14.0
## How far from the guide a point can be and still be cut by it.
const REACH_M: float = 90.0
## Spacing of the profile samples along the guide.
const STEP_M: float = 2.0
## Where several formations reach a point, a farther one's cut counts e^(-extra distance / this).
const BLEND_M: float = 4.0
## How far under a draped box's top the ground may be cut, so the box's top edge stays in the silt (#2484).
const BOX_BURY_M: float = 0.3


## What the cut needs along one formation's guide, one entry per sample (every [member step_m] along the guide; heights
## above [member base], as in [RockCarvePlan]).
class Profile:
	extends RefCounted
	var closed: bool = false
	var step_m: float = STEP_M
	var line: PackedVector2Array = PackedVector2Array()
	var tangent: PackedVector2Array = PackedVector2Array()
	var normal: PackedVector2Array = PackedVector2Array()
	## World height the others are measured from.
	var base: PackedFloat32Array = PackedFloat32Array()
	## v of the face at its foot height (it leans back from there by the batter).
	var wall: PackedFloat32Array = PackedFloat32Array()
	## The foot the face stands on, a fifth of the way up the band, and the slab's top.
	var foot: PackedFloat32Array = PackedFloat32Array()
	var yq: PackedFloat32Array = PackedFloat32Array()
	var top: PackedFloat32Array = PackedFloat32Array()
	## How far out the foot lay before the cut.
	var foot_v: PackedFloat32Array = PackedFloat32Array()
	## 0..1: how much rock stands.
	var w: PackedFloat32Array = PackedFloat32Array()
	## The lowest foot (the batter's origin) and the batter's tangent.
	var foot_min: float = 0.0
	var tanb: float = 0.0
	## The rim cap of a chasm wall (M36.7), or null.
	var cap: RockRim.Cap = null
	## The drape (#2484), per sample: the brow and the box's back (empty when the carve does not drape), and the run
	## slope's tangent. Between them the rock's top falls from the slab's top at that slope, and no cut goes below it.
	var brow: PackedFloat32Array = PackedFloat32Array()
	var back: PackedFloat32Array = PackedFloat32Array()
	var drape_tan: float = 0.0

	## The world height of the draped box's top at (u, v) from sample i (a towards the next), or -INF outside the box.
	func box_top(i: int, a: float, v: float) -> float:
		if brow.is_empty():
			return -INF
		var n: int = line.size()
		var i1: int = (i + 1) % n if closed else mini(i + 1, n - 1)
		if lerpf(w[i], w[i1], a) < 0.25:
			return -INF
		var br: float = lerpf(brow[i], brow[i1], a)
		if v > br or v < lerpf(back[i], back[i1], a):
			return -INF
		return lerpf(base[i], base[i1], a) + lerpf(top[i], top[i1], a) - drape_tan * (br - v)

	## How far from the guide the cut reaches: further behind a capped rim.
	func reach_m() -> float:
		var r: float = maxf(REACH_M, -RockCarvePlan._min(cap.front) + cap.back + 10.0) if cap != null else REACH_M
		return maxf(r, -RockCarvePlan._min(back) + 2.0) if not back.is_empty() else r

	func size() -> int:
		return line.size()

	## The world height the ground is cut to at (u, v) from sample i (fraction a towards the next), given the natural
	## height there.
	func lowered(i: int, a: float, v: float, natural: float) -> float:
		var n: int = line.size()
		var i1: int = (i + 1) % n if closed else mini(i + 1, n - 1)
		var wt: float = lerpf(w[i], w[i1], a)
		if wt <= 0.0:
			return natural
		var b: float = lerpf(base[i], base[i1], a)
		var wl: float = lerpf(wall[i], wall[i1], a)
		var ft: float = lerpf(foot[i], foot[i1], a)
		var q: float = lerpf(yq[i], yq[i1], a)
		var tp: float = lerpf(top[i], top[i1], a)
		var fv: float = lerpf(foot_v[i], foot_v[i1], a)
		var h: float = natural - b
		# The floor at the foot, banked up against the rock.
		var vf: float = wl - tanb * (ft - foot_min)  # the face at its own foot
		var lid: float = ft + APRON_M * clampf(1.0 - (v - vf) / APRON_REACH_M, 0.0, 1.0)
		# Under the rock: the deepest a face can be set back at height y is
		# v = wall - tanb * (y - foot_min) - SETBACK_SLOPE * max(y - yq, 0) - SETBACK_ALLOW_M; less the margin. The ground
		# at v is cut to the height y where that limit stands.
		# (wall is the face's v at the lowest foot's height, so at height y the face stands at wall - tanb * (y - foot_min).)
		var room: float = wl - SETBACK_ALLOW_M - MARGIN_M - v
		var y: float = foot_min + room / maxf(tanb, 1.0e-3)
		if y > q:
			y = (room + tanb * foot_min + SETBACK_SLOPE * q) / (tanb + SETBACK_SLOPE)
		lid = maxf(lid, y)
		# Behind the top's front, the silt banks back up: behind a rim cap more gently, back to the ground as it was
		# well behind it.
		var vt: float = wl - tanb * (tp - foot_min)
		if v < vt:
			if cap == null:
				lid = maxf(lid, tp + 0.35 + BANK * (vt - v))
			else:
				lid = maxf(lid, tp + 0.35 + lerpf(cap.bank[i], cap.bank[i1], a) * (vt - v))
				var kb: float = clampf((vt - v - RockRim.BANK_KEEP_M) / RockRim.BANK_KEEP_OVER_M, 0.0, 1.0)
				lid += kb * kb * (3.0 - 2.0 * kb) * (maxf(h, lid) - lid)
		# Out in front, the cut eases out past where the foot lay.
		var k: float = clampf((fv + EASE_PAST_FOOT_M + EASE_M - v) / EASE_M, 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k)
		var out: float = natural + wt * k * minf(lid - h, 0.0)
		# The silt lies no higher than the tops of the rim's slabs near the rim.
		return cap.limit(i, a, v, out) if cap != null else out


## The profile of a formation, from its plan (heights relative to the plan's base).
static func profile(plan: RockCarvePlan) -> Profile:
	var fm: RockFormations.Formation = plan.formation
	var p: Profile = Profile.new()
	p.closed = plan.closed
	p.step_m = plan.ds
	p.line = fm.line
	p.tangent = fm.tangent
	p.normal = fm.normal
	p.base = plan.base_u
	p.wall = plan.wall_u
	p.foot = plan.ft_u
	p.yq = plan.yq_u
	p.top = plan.top_slab
	p.foot_v = fm.foot_v
	p.w.resize(plan.n_l)
	for i: int in plan.n_l:
		p.w[i] = plan.w_end(plan.us[i])
	p.foot_min = plan.foot
	p.tanb = plan.tanb
	if plan.style.drape:
		RockCarve.drape_profile(plan)
		p.brow = plan.brow_v
		p.back = plan.back_v
		p.drape_tan = tan(deg_to_rad(plan.style.run_slope_deg))
	return p


## What the cut stage gives: the ground after the cut, and each formation's profile (in the formations' order).
class Result:
	extends RefCounted
	var height: TerrainGrid = null
	var profiles: Array[Profile] = []
	## The cells the cut lowered, and their heights before it (the carve stands on the ground as it was, M36.5).
	var uncut_cells: PackedInt32Array = PackedInt32Array()
	var uncut_heights: PackedFloat32Array = PackedFloat32Array()
	var log: PackedStringArray = PackedStringArray()


## The cut stage: each formation's profile, at [constant STEP_M] along its guide, from the ground as it was, then the
## ground cut back to all of them. Serial: built on threads it was slower (every thread reads the same grid and arrays,
## and their reference counts are shared).
static func run(formations: Array[RockFormations.Formation], height: TerrainGrid, rules: RockFormationRules) -> Result:
	var res: Result = Result.new()
	if rules == null or not rules.cut or formations.is_empty():
		res.height = height
		for fm: RockFormations.Formation in formations:
			res.profiles.append(null)
		res.log.append("rock cut: none")
		return res
	var style: RockCarveStyle = rules.carve_style()
	var n_caps: int = 0
	var n_slabs: int = 0
	var cap_us: int = 0
	for fm: RockFormations.Formation in formations:
		var coarse: RockFormations.Formation = fm.decimated(maxi(1, roundi(STEP_M / fm.step_m)))
		var plan: RockCarvePlan = RockCarvePlan.build(coarse, height, style, true)
		var p: Profile = profile(plan)
		if (fm.kind == &"chasm" or rules.rim_cliffs) and rules.rim_share > 0.0:
			var tc: int = Time.get_ticks_usec()
			p.cap = RockRim.layout(plan, p, height, rules.rim_share, rules.rim_bed_m)
			cap_us += Time.get_ticks_usec() - tc
			if p.cap != null:
				n_caps += 1
				n_slabs += p.cap.slabs.size()
		res.profiles.append(p)
	res.height = cut_grid(height, Field.from_profiles(res.profiles))
	var lowered: int = 0
	var most: float = 0.0
	for k: int in height.data.size():
		var d: float = height.data[k] - res.height.data[k]
		if d > 0.0:
			res.uncut_cells.append(k)
			res.uncut_heights.append(height.data[k])
		if d > 0.05:
			lowered += 1
		most = maxf(most, d)
	res.log.append("rock cut: %d formations, %d cells lowered, deepest %.1f m; %d rim caps of %d slabs (%d ms)" % [
			formations.size(), lowered, most, n_caps, n_slabs, cap_us / 1000])
	return res


## Every formation's profile, binned for finding the samples near a point. Read-only once made: safe to share between
## threads (the detail tiles).
class Field:
	extends RefCounted
	const BIN_M: float = 48.0
	var profiles: Array[Profile] = []
	## Per profile: the area it can cut, and its samples by bin (Vector2i -> PackedInt32Array).
	var reach: Array[Rect2] = []
	var bins: Array[Dictionary] = []

	static func make(formations: Array[RockFormations.Formation]) -> Field:
		var ps: Array[Profile] = []
		for fm: RockFormations.Formation in formations:
			ps.append(fm.cut)
		return from_profiles(ps)

	static func from_profiles(ps: Array[Profile]) -> Field:
		var f: Field = Field.new()
		for p: Profile in ps:
			if p != null and p.size() >= 2:
				f.profiles.append(p)
		for p: Profile in f.profiles:
			var r: Rect2 = Rect2(p.line[0], Vector2.ZERO)
			var b: Dictionary = {}
			for i: int in p.size():
				r = r.expand(p.line[i])
				var key: Vector2i = Vector2i(floori(p.line[i].x / BIN_M), floori(p.line[i].y / BIN_M))
				if not b.has(key):
					b[key] = PackedInt32Array()
				var l: PackedInt32Array = b[key] as PackedInt32Array
				l.append(i)
				b[key] = l
			f.reach.append(r.grow(p.reach_m()))
			f.bins.append(b)
		return f

	func is_empty() -> bool:
		return profiles.is_empty()

	## The profiles that can cut anywhere in `rect`.
	func touching(rect: Rect2) -> PackedInt32Array:
		var out: PackedInt32Array = PackedInt32Array()
		for pi: int in profiles.size():
			if reach[pi].intersects(rect, true):
				out.append(pi)
		return out

	## The ground at world (x, z), natural height `natural`, after the cut of every formation (or of those in `only`):
	## the cuts of the formations whose guides reach the point, weighted by how near each guide is.
	func height_at(x: float, z: float, natural: float, only: PackedInt32Array = PackedInt32Array()) -> float:
		var q: Vector2 = Vector2(x, z)
		var count: int = only.size() if not only.is_empty() else profiles.size()
		var cuts: PackedFloat32Array = PackedFloat32Array()
		var dists: PackedFloat32Array = PackedFloat32Array()
		var nearest: float = INF
		var floor_y: float = -INF  # the top of a draped box the point lies in: no cut goes below it (#2484)
		for k: int in count:
			var pi: int = only[k] if not only.is_empty() else k
			if reach[pi].has_point(q):
				var c: Vector3 = _cut(pi, q, natural)
				floor_y = maxf(floor_y, c.z)
				if is_finite(c.y):
					cuts.append(c.x)
					dists.append(c.y)
					nearest = minf(nearest, c.y)
		var out: float = natural
		if cuts.size() == 1:
			out = natural - cuts[0]
		elif cuts.size() > 1:
			var num: float = 0.0
			var den: float = 0.0
			for k: int in cuts.size():
				var wk: float = exp(-(dists[k] - nearest) / BLEND_M)
				num += wk * cuts[k]
				den += wk
			out = natural - (num / den if den > 0.0 else 0.0)
		return maxf(out, minf(natural, floor_y - BOX_BURY_M))

	## One formation's cut at q, from its nearest sample within reach.
	func _lowered(pi: int, q: Vector2, natural: float) -> float:
		return natural - _cut(pi, q, natural).x

	## How deep one formation cuts at q (x, from its nearest sample within reach), and how far q is from its guide
	## (y: |v|; INF where the guide does not reach, past an open end or beyond [method Profile.reach_m]).
	func _cut(pi: int, q: Vector2, natural: float) -> Vector3:
		var p: Profile = profiles[pi]
		var b: Dictionary = bins[pi]
		var reach_m: float = p.reach_m()
		var r: int = ceili(reach_m / BIN_M)
		var c: Vector2i = Vector2i(floori(q.x / BIN_M), floori(q.y / BIN_M))
		var best_d: float = reach_m * reach_m
		var i: int = -1
		for bz: int in range(c.y - r, c.y + r + 1):
			for bx: int in range(c.x - r, c.x + r + 1):
				var key: Vector2i = Vector2i(bx, bz)
				if not b.has(key):
					continue
				for j: int in b[key] as PackedInt32Array:
					var d2: float = p.line[j].distance_squared_to(q)
					if d2 < best_d:
						best_d = d2
						i = j
		if i < 0:
			return Vector3(0.0, INF, -INF)
		var n: int = p.size()
		var along: float = (q - p.line[i]).dot(p.tangent[i]) / p.step_m
		# Between this sample and its neighbour on the side the point lies.
		var i0: int = i
		var a: float = along
		if along < 0.0:
			if not p.closed and i == 0:
				return Vector3(0.0, INF, -INF)  # past the open start: no rock there
			i0 = posmod(i - 1, n)
			a = 1.0 + along
		elif not p.closed and i == n - 1:
			return Vector3(0.0, INF, -INF)  # past the open end
		a = clampf(a, 0.0, 1.0)
		var i1: int = (i0 + 1) % n
		var org: Vector2 = p.line[i0].lerp(p.line[i1], a)
		var nrm: Vector2 = p.normal[i0].lerp(p.normal[i1], a).normalized()
		var v: float = (q - org).dot(nrm)
		return Vector3(natural - p.lowered(i0, a, v, natural), absf(v), p.box_top(i0, a, v))


## The macro height grid after the cut: a new grid, `height` itself is left as it was.
static func cut_grid(height: TerrainGrid, field: Field) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(height.nx, height.nz, height.cell_m)
	g.data = height.data.duplicate()
	var mark: PackedInt32Array = PackedInt32Array()
	mark.resize(height.nx * height.nz)
	mark.fill(-1)
	# Per cell, the formations that can cut it: one, or (cell -> PackedInt32Array) where several can.
	var first: PackedInt32Array = PackedInt32Array()
	first.resize(height.nx * height.nz)
	first.fill(-1)
	var more: Dictionary = {}
	var touched: PackedInt32Array = PackedInt32Array()
	var cells: PackedInt32Array = PackedInt32Array()
	for pi: int in field.profiles.size():
		var p: Profile = field.profiles[pi]
		# The cells of the band the cut can reach, from well behind the guide to past the foot: sampled every 2 m along
		# and 5 m across, so every 10 m cell in it is hit.
		cells.clear()
		var along: int = maxi(1, floori(height.cell_m * 0.2 / p.step_m))
		var i: int = 0
		while i < p.size():
			var v: float = -p.reach_m()
			var v_end: float = minf(p.foot_v[i] + EASE_PAST_FOOT_M + EASE_M, REACH_M) + height.cell_m
			while v <= v_end:
				var x: Vector2 = p.line[i] + p.normal[i] * v
				var c: Vector2i = height.world_to_cell(x.x, x.y)
				var k: int = height.index(c.x, c.y)
				if mark[k] != pi:
					mark[k] = pi
					cells.append(k)
				v += height.cell_m * 0.5
			i += along
		for k: int in cells:
			if first[k] < 0:
				first[k] = pi
				touched.append(k)
			else:
				var l: PackedInt32Array = more.get(k, PackedInt32Array([first[k]])) as PackedInt32Array
				l.append(pi)
				more[k] = l
	for k: int in touched:
		var w: Vector2 = height.cell_to_world(k % height.nx, k / height.nx)
		var only: PackedInt32Array = more.get(k, PackedInt32Array([first[k]])) as PackedInt32Array
		g.data[k] = minf(g.data[k], field.height_at(w.x, w.y, height.data[k], only))
	return g
