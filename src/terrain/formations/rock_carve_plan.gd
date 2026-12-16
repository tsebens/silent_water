class_name RockCarvePlan
extends RefCounted
## The profiles one rock formation is carved from (M36.2, #2410): everything the prototype's `build` works out before it
## cuts a cell (`tools/cliff_spike/cliff4.py`, #2302), along the guide of a [RockFormations.Formation].
##
## Frame: u runs along the guide from its first sample (0 to [member u_hi]), v out of the face (downslope), y up. Heights
## are measured from [member base_u], the more level of the face's top and foot lines, so the beds lie level with it;
## [method world] puts it back. The ground is the 10 m height grid, sampled on lines out from the guide.
##
## Built once per formation, deterministic, no randomness: the cuts are [RockCarve].

## Spacing of the ground samples on a line out from the guide (the prototype's 0.5 m).
const V_STEP_M: float = 1.0
## How far back and out from the guide the ground is sampled.
const V_REACH_M: float = 60.0
## u distance beyond which another stretch of the same guide can stand behind this one (a spur's far side).
const ROOM_FAR_M: float = 30.0
## Half-width of the lane behind a sample in which the far side is looked for.
const ROOM_SIDE_M: float = 4.0
## Look no further back than this for the far side.
const ROOM_MAX_M: float = 200.0
## The draped route's pieces (#2484): along the guide the face is fitted in straight pieces, each its own box. Within a
## piece the top and the base lines slope no more than SEG_SLOPE_DEG and stay within SEG_TOL_M of the land, and the box's
## back changes by no more than SEG_BACK_SLOPE per metre and stays within SEG_BACK_TOL_M; where a fit cannot hold, a new
## piece starts. Pieces run SEG_MIN_M to SEG_MAX_M.
const SEG_SLOPE_DEG: float = 9.0
const SEG_TOL_M: float = 3.0
const SEG_BACK_SLOPE: float = 0.5
const SEG_BACK_TOL_M: float = 6.0
const SEG_MIN_M: float = 20.0
const SEG_MAX_M: float = 160.0

var formation: RockFormations.Formation = null
var height: TerrainGrid = null
var style: RockCarveStyle = null
var seed_value: int = 0
var closed: bool = false
## Samples along the guide, their spacing, u of each, and the guide's extent in u.
var n_l: int = 0
var ds: float = 1.0
var us: PackedFloat32Array = PackedFloat32Array()
var u_lo: float = 0.0
var u_hi: float = 0.0
## The guide's length (the period of a ring).
var length_m: float = 0.0
## Curvature along the guide: > 0 where lines going back from it converge (1 / the distance behind where they meet).
var curv: PackedFloat32Array = PackedFloat32Array()
## Room behind each sample before the guide comes round again (INF where it never does).
var room_b: PackedFloat32Array = PackedFloat32Array()
## Samples of the same guide facing another way close behind each sample (the far side of a spur or a sharp nose),
## within the block's reach plus 60 m: sample index -> PackedInt32Array. [member opp_near] marks those within 40 m.
var opp: Dictionary = {}
var opp_near: PackedByteArray = PackedByteArray()
## The ground on lines out from the guide: [member n_v] samples from [member v_lo] every [member v_step]. (Coarser in
## the seabed cut's plan moved its wall line from the carve's by a metre, enough to bury the foot of a block's side.)
var n_v: int = 0
var v_step: float = V_STEP_M
var v_lo: float = 0.0
## Raw world heights, row-major by u sample (n_l rows of n_v).
var ground: PackedFloat32Array = PackedFloat32Array()
## Index of v = 0 in a ground row.
var j0: int = 0
## Heights are measured from this, per u sample.
var base_u: PackedFloat32Array = PackedFloat32Array()
## The band's top and foot, above the base.
var top_u: PackedFloat32Array = PackedFloat32Array()
var bot_u: PackedFloat32Array = PackedFloat32Array()
## The foot the face stands on, and the lowest of it.
var ft_u: PackedFloat32Array = PackedFloat32Array()
var foot: float = 0.0
## Where the batter is measured from: below the lowest foot.
var y0: float = 0.0
var tanb: float = 0.0
var drop_u: PackedFloat32Array = PackedFloat32Array()
## A fifth of the way up the band: no cell is set back under the slope below it.
var yq_u: PackedFloat32Array = PackedFloat32Array()
## v of the face at its foot height, per u (the wall leans back from here by the batter).
var wall_u: PackedFloat32Array = PackedFloat32Array()
## The slab's top and bottom, per u, and the highest top.
var top_slab: PackedFloat32Array = PackedFloat32Array()
var bot_slab: PackedFloat32Array = PackedFloat32Array()
var top_max: float = 0.0
## How much rock stands, 0..1, per u: fades where the ground behind cannot hold the wall up (an open end's taper is
## applied on top, in [method w_end]).
var w_ground: PackedFloat32Array = PackedFloat32Array()
## The drape's brow per sample, set by [method RockCarve.drape] (#2484); empty when the style does not drape.
var brow_v: PackedFloat32Array = PackedFloat32Array()
## And the back of its box, per sample.
var back_v: PackedFloat32Array = PackedFloat32Array()
## The face's real top edge per sample, set back with its cells (the cap plates' front, [method RockCarve.drape]).
var edge_v: PackedFloat32Array = PackedFloat32Array()
## The pieces (empty when the style does not drape): where each starts in u and its first sample, its base line and its
## top line (world, above the base) as (height at its start, slope).
var seg_lo: PackedFloat32Array = PackedFloat32Array()
var seg_i: PackedInt32Array = PackedInt32Array()
var seg_base: PackedVector2Array = PackedVector2Array()
var seg_top: PackedVector2Array = PackedVector2Array()
## Per step (indexed by the piece that starts there), how far the taller side's end recedes per metre it stands over the
## lower side's top ([method RockCarve._step_ends]).
var step_share: PackedFloat32Array = PackedFloat32Array()


## `lite`: only what the seabed cut needs ([RockCut]): no list of the opposing stretches (so no trimming at them).
static func build(fm: RockFormations.Formation, grid: TerrainGrid, carve_style: RockCarveStyle, lite: bool = false) -> RockCarvePlan:
	var p: RockCarvePlan = RockCarvePlan.new()
	p.formation = fm
	p.height = grid
	p.style = carve_style
	p.seed_value = fm.seed_value
	p.closed = fm.closed
	p.n_l = fm.size()
	p.ds = fm.step_m
	p.length_m = fm.length_m()
	p.us.resize(p.n_l)
	for i: int in p.n_l:
		p.us[i] = i * p.ds
	p.u_lo = 0.0
	p.u_hi = p.length_m if p.closed else p.us[p.n_l - 1]
	p._curvature()
	p._room_and_opposites(not lite)
	p._sample_ground()
	p._profiles()
	if carve_style.drape:
		p._segment()
	return p


# --- lookups ---

## Linear interpolation of a per-sample array at u (wrapping round a ring, clamped at an open end).
func ip(u: float, arr: PackedFloat32Array) -> float:
	var f: float = (u - u_lo) / ds
	if closed:
		f = fposmod(f, float(n_l))
		var i0: int = int(f) % n_l
		return lerpf(arr[i0], arr[(i0 + 1) % n_l], f - floor(f))
	f = clampf(f, 0.0, n_l - 1.0)
	var i: int = mini(int(f), n_l - 2)
	return lerpf(arr[i], arr[i + 1], f - i)


## The nearest sample to u.
func iu(u: float) -> int:
	var i: int = roundi((u - u_lo) / ds)
	return posmod(i, n_l) if closed else clampi(i, 0, n_l - 1)


## World (x, z) of (u, v). Past an open end the guide runs straight on.
func xz(u: float, v: float) -> Vector2:
	var fm: RockFormations.Formation = formation
	if closed:
		return fm.point(fposmod(u - u_lo, length_m), v)
	var uc: float = clampf(u, u_lo, u_hi)
	var p: Vector2 = fm.point(uc, v)
	if u != uc:
		p += fm.tangent[0 if u < u_lo else n_l - 1] * (u - uc)
	return p


## World position of a point (u, y above the base, v); with a piece `sid` (#2484), above that piece's own base line, so
## the step between pieces stays a step.
func world(u: float, y: float, v: float, sid: int = -1) -> Vector3:
	var q: Vector2 = xz(u, v)
	return Vector3(q.x, y + (base_line(sid, u) if sid >= 0 else ip(u, base_u)), q.y)


## The piece u lies in (-1 without pieces).
func seg_at(u: float) -> int:
	if seg_lo.is_empty():
		return -1
	var k: int = seg_lo.bsearch(u, true) - 1
	return clampi(k, 0, seg_lo.size() - 1)


## Piece `sid`'s base line at u (world height).
func base_line(sid: int, u: float) -> float:
	return seg_base[sid].x + seg_base[sid].y * (u - seg_lo[sid])


## Piece `sid`'s top at u, above its base.
func top_line(sid: int, u: float) -> float:
	return seg_top[sid].x + seg_top[sid].y * (u - seg_lo[sid]) - base_line(sid, u)


## A line fitted to arr over samples a..b: its slope capped at `most`, its height (at us[a]) the mean, and the worst miss.
func _fit(arr: PackedFloat32Array, a: int, b: int, most: float) -> Vector3:
	var span: float = us[b] - us[a]
	var sl: float = clampf((arr[b] - arr[a]) / maxf(span, 1.0e-6), -most, most)
	var c: float = 0.0
	for k: int in range(a, b + 1):
		c += arr[k] - sl * (us[k] - us[a])
	c /= float(b - a + 1)
	var err: float = 0.0
	for k: int in range(a, b + 1):
		err = maxf(err, absf(arr[k] - c - sl * (us[k] - us[a])))
	return Vector3(c, sl, err)


## Fits the pieces (#2484) and puts the profiles on them: within a piece the base and the top are its straight lines,
## so its beds lie straight, and every height measured from the base keeps its world height (the foot still follows
## the ground).
func _segment() -> void:
	var tw: PackedFloat32Array = PackedFloat32Array()
	tw.resize(n_l)
	for i: int in n_l:
		tw[i] = base_u[i] + top_slab[i]
	RockCarve.drape_profile(self)
	var bk: PackedFloat32Array = back_v.duplicate()
	brow_v = PackedFloat32Array()
	back_v = PackedFloat32Array()
	var smax: float = tan(deg_to_rad(SEG_SLOPE_DEG))
	var a: int = 0
	var starts: PackedInt32Array = PackedInt32Array()
	while a < n_l - 1:
		starts.append(a)
		var last: int = -1
		var b: int = a + 1
		while b < n_l:
			var span: float = us[b] - us[a]
			if span > SEG_MAX_M:
				break
			var ok: bool = _fit(tw, a, b, smax).z <= SEG_TOL_M and _fit(base_u, a, b, smax).z <= SEG_TOL_M \
					and _fit(bk, a, b, SEG_BACK_SLOPE).z <= SEG_BACK_TOL_M
			if ok:
				last = b
			elif span >= SEG_MIN_M:
				break
			b += 1
		if last < 0 or us[last] - us[a] < SEG_MIN_M:
			last = mini(b, n_l - 1)
		if n_l - 1 - last > 0 and us[n_l - 1] - us[last] < 0.5 * SEG_MIN_M:
			last = n_l - 1  # no short piece left at the end
		a = last
	for s: int in starts.size():
		var ia: int = starts[s]
		var ib: int = starts[s + 1] if s + 1 < starts.size() else n_l - 1
		var fb: Vector3 = _fit(base_u, ia, ib, smax)
		var ft: Vector3 = _fit(tw, ia, ib, smax)
		seg_lo.append(us[ia])
		seg_i.append(ia)
		seg_base.append(Vector2(fb.x, fb.y))
		seg_top.append(Vector2(ft.x, ft.y))
	for i: int in n_l:
		var sid: int = seg_at(us[i])
		var b_new: float = base_line(sid, us[i])
		var d: float = base_u[i] - b_new
		top_u[i] += d
		bot_u[i] += d
		ft_u[i] += d
		yq_u[i] += d
		bot_slab[i] += d
		base_u[i] = b_new
		top_slab[i] = maxf(top_line(sid, us[i]), yq_u[i] + 1.0)
	foot = _min(ft_u)
	y0 = foot - 4.0
	top_max = _max(top_slab)


## The ground at (u, v), above the base.
func nat(u: float, v: float) -> float:
	var q: Vector2 = xz(u, v)
	return height.sample(q.x, q.y) - ip(u, base_u)


## Ground sample k of row i (k from v_lo), above the base of that row.
func ground_at(i: int, k: int) -> float:
	return ground[i * n_v + clampi(k, 0, n_v - 1)] - base_u[i]


func v_of(k: int) -> float:
	return v_lo + k * v_step


## The wall's v at height y (above the base) at u: its foot line leaning back by the batter.
func wall(u: float) -> float:
	return ip(u, wall_u)


## 0..1: how much rock stands at u (the open ends' taper times [member w_ground]).
func w_end(u: float) -> float:
	var w: float = ip(u, w_ground)
	if closed:
		return w
	var t: float = clampf(minf(u - u_lo, u_hi - u) / style.taper, 0.0, 1.0)
	return pow(t, 0.7) * w


# --- the profiles ---

func _curvature() -> void:
	var fm: RockFormations.Formation = formation
	curv.resize(n_l)
	for i: int in n_l:
		var a: int = (i - 1 + n_l) % n_l if closed else maxi(i - 1, 0)
		var b: int = (i + 1) % n_l if closed else mini(i + 1, n_l - 1)
		var span: float = (b - a + n_l) % n_l if closed else float(b - a)
		var dn: Vector2 = (fm.normal[b] - fm.normal[a]) / maxf(span, 1.0)
		curv[i] = dn.dot(fm.tangent[i]) / ds


## Distance along the guide between samples i and j (the shorter way round a ring).
func _du(i: int, j: int) -> float:
	var d: float = absf(us[i] - us[j])
	return minf(d, length_m - d) if closed else d


func _room_and_opposites(lists: bool = true) -> void:
	var fm: RockFormations.Formation = formation
	room_b.resize(n_l)
	room_b.fill(INF)
	opp_near.resize(n_l)
	opp_near.fill(0)
	var bin_m: float = 16.0
	var bins: Dictionary = {}
	for j: int in n_l:
		var key: Vector2i = Vector2i(floori(fm.line[j].x / bin_m), floori(fm.line[j].y / bin_m))
		if not bins.has(key):
			bins[key] = PackedInt32Array()
		var l: PackedInt32Array = bins[key] as PackedInt32Array
		l.append(j)
		bins[key] = l
	var opp_reach: float = style.deep + 60.0
	var near_reach: float = style.deep + 40.0
	var r_opp: int = ceili(opp_reach / bin_m)
	for i: int in n_l:
		var p: Vector2 = fm.line[i]
		var t: Vector2 = fm.tangent[i]
		var n: Vector2 = fm.normal[i]
		# The room behind: the bins along the lane straight back from the sample.
		var seen: Dictionary = {}
		var back_t: float = 0.0
		while back_t <= ROOM_MAX_M + bin_m and back_t < room_b[i] + bin_m:
			for side: float in [-ROOM_SIDE_M, 0.0, ROOM_SIDE_M]:
				var x: Vector2 = p - n * back_t + t * side
				var key: Vector2i = Vector2i(floori(x.x / bin_m), floori(x.y / bin_m))
				if seen.has(key) or not bins.has(key):
					continue
				seen[key] = true
				for j: int in bins[key] as PackedInt32Array:
					var w: Vector2 = fm.line[j] - p
					var back: float = -w.dot(n)
					if back > 0.0 and back < room_b[i] and absf(w.dot(t)) < ROOM_SIDE_M and _du(i, j) > ROOM_FAR_M:
						room_b[i] = back
			back_t += ROOM_SIDE_M
		if not lists:
			continue
		# Stretches facing another way close behind.
		var c: Vector2i = Vector2i(floori(p.x / bin_m), floori(p.y / bin_m))
		var mine: PackedInt32Array = PackedInt32Array()
		for bz: int in range(c.y - r_opp, c.y + r_opp + 1):
			for bx: int in range(c.x - r_opp, c.x + r_opp + 1):
				var key: Vector2i = Vector2i(bx, bz)
				if not bins.has(key):
					continue
				for j: int in bins[key] as PackedInt32Array:
					var w: Vector2 = fm.line[j] - p
					var back: float = -w.dot(n)
					if back <= 0.0 or n.dot(fm.normal[j]) >= 0.5:
						continue
					var dist: float = w.length()
					if dist < opp_reach and _du(i, j) > 6.0:
						mine.append(j)
						if dist < near_reach:
							opp_near[i] = 1
		if not mine.is_empty():
			opp[i] = mine


func _sample_ground() -> void:
	v_lo = -V_REACH_M
	n_v = int(2.0 * V_REACH_M / v_step) + 1
	j0 = int(V_REACH_M / v_step)
	ground.resize(n_l * n_v)
	var fm: RockFormations.Formation = formation
	# [method TerrainGrid.sample] inline: this is most of the plan's time.
	var data: PackedFloat32Array = height.data
	var gnx: int = height.nx
	var gnz: int = height.nz
	var inv: float = 1.0 / height.cell_m
	var ox: float = height.width_m() * 0.5
	var oz: float = height.length_m() * 0.5
	for i: int in n_l:
		var p: Vector2 = fm.line[i]
		var nrm: Vector2 = fm.normal[i]
		for k: int in n_v:
			var v: float = v_lo + k * v_step
			var fx: float = clampf((p.x + nrm.x * v + ox) * inv, 0.0, gnx - 1.0)
			var fz: float = clampf((p.y + nrm.y * v + oz) * inv, 0.0, gnz - 1.0)
			var i0: int = mini(int(fx), gnx - 2)
			var jz: int = mini(int(fz), gnz - 2)
			var tx: float = fx - i0
			var tz: float = fz - jz
			var r0: int = jz * gnx + i0
			var r1: int = r0 + gnx
			var a: float = data[r0] + (data[r0 + 1] - data[r0]) * tx
			var b: float = data[r1] + (data[r1 + 1] - data[r1]) * tx
			ground[i * n_v + k] = a + (b - a) * tz


func _smooth(a: PackedFloat32Array, sigma_m: float) -> PackedFloat32Array:
	return RockFormations.smooth_values(a, closed, sigma_m / ds)


func _profiles() -> void:
	var fm: RockFormations.Formation = formation
	var top_w: PackedFloat32Array = fm.top
	var bot_w: PackedFloat32Array = fm.foot
	var ref: PackedFloat32Array = top_w if _ptp(top_w) < _ptp(bot_w) else bot_w
	var ref_min: float = _min(ref)
	base_u.resize(n_l)
	top_u.resize(n_l)
	bot_u.resize(n_l)
	ft_u.resize(n_l)
	drop_u.resize(n_l)
	yq_u.resize(n_l)
	for i: int in n_l:
		base_u[i] = ref[i] - ref_min
		top_u[i] = top_w[i] - base_u[i]
		bot_u[i] = bot_w[i] - base_u[i]
		ft_u[i] = bot_u[i] - 0.5
		drop_u[i] = maxf(top_u[i] - bot_u[i], 1.0)
		yq_u[i] = bot_u[i] + 0.2 * drop_u[i]
	foot = _min(ft_u)
	y0 = foot - 4.0
	tanb = tan(deg_to_rad(style.batter_deg))
	# The face at its foot: where the ground, going out from the back of the reach, first falls below a fifth of the
	# way up the band (the back of the reach if it never does, as the prototype: the wall then stays buried).
	var cr: PackedFloat32Array = PackedFloat32Array()
	cr.resize(n_l)
	for i: int in n_l:
		var g: float = INF
		var at: float = v_of(0)
		for k: int in n_v:
			g = minf(g, ground_at(i, k))
			if g < yq_u[i]:
				at = v_of(k)
				break
		cr[i] = at
	cr = _smooth(cr, 10.0)
	wall_u.resize(n_l)
	for i: int in n_l:
		wall_u[i] = cr[i] + tanb * (ft_u[i] - foot)
	w_ground.resize(n_l)
	w_ground.fill(1.0)
	top_slab = _tops()
	# A wall stands no taller than the ground behind its top: where the ground under and just behind the face does not
	# come up to most of the wall's height, the rock fades out, as at an open end. Not where the wall has two sides.
	var wg: PackedFloat32Array = PackedFloat32Array()
	wg.resize(n_l)
	for i: int in n_l:
		var vt: float = wall_u[i] - tanb * (top_slab[i] - foot)
		var span: float = top_slab[i] - yq_u[i]
		# The prototype looked 8 m behind the top, which suits the near-upright faces it was tuned on. The generator's
		# faces are steep slopes, the ground coming up to the top only a wall's height back, so look that far back
		# (no further than the blocks reach): a slope of about 45 degrees or more holds the wall, a pocket's ramp does not.
		var look: float = clampf(span, 0.0, style.deep) if style.look_back < 0.0 else style.look_back
		var g_best: float = -INF
		var v: float = 0.0
		while v >= minf(vt - 8.0, 0.0) - look:
			g_best = maxf(g_best, nat(us[i], v))
			v -= 2.0
		var r_g: float = (g_best + style.cap - yq_u[i]) / maxf(span, 1.0e-6)
		wg[i] = 1.0 if (is_finite(room_b[i]) or span < 1.0) else clampf((r_g - 0.6) / 0.3, 0.0, 1.0)
	var wmin: PackedFloat32Array = PackedFloat32Array()
	wmin.resize(n_l)
	var k_reach: int = maxi(1, roundi(5.0 / ds))
	for i: int in n_l:
		var m: float = INF
		for k: int in range(-k_reach, k_reach + 1):
			var j: int = posmod(i + k, n_l) if closed else clampi(i + k, 0, n_l - 1)
			m = minf(m, wg[j])
		wmin[i] = m
	w_ground = _smooth(wmin, 6.0)
	top_slab = _tops()
	bot_slab.resize(n_l)
	for i: int in n_l:
		bot_slab[i] = ft_u[i] - 4.0
	top_max = _max(top_slab)


## The slab's top per sample, tapering to a fifth of the way up the band where the rock fades.
func _tops() -> PackedFloat32Array:
	var t: PackedFloat32Array = PackedFloat32Array()
	t.resize(n_l)
	for i: int in n_l:
		t[i] = yq_u[i] + (bot_u[i] + drop_u[i] + style.cap - yq_u[i]) * w_end(us[i])
	return t


static func _min(a: PackedFloat32Array) -> float:
	var m: float = INF
	for x: float in a:
		m = minf(m, x)
	return m


static func _max(a: PackedFloat32Array) -> float:
	var m: float = -INF
	for x: float in a:
		m = maxf(m, x)
	return m


static func _ptp(a: PackedFloat32Array) -> float:
	return _max(a) - _min(a)
