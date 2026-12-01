class_name MacroErosion
extends RefCounted
## Stage 3, macro erosion, on the 10 m grid taken from the landforms stage: stream-power incision, talus slump,
## transport-limited sediment routing, directional fans at channel mouths, basin ponds and mudflat fill. Returns
## the eroded height, a sediment-thickness grid and the flow accumulation, with every sub-stage timed. A port of
## tools/terrain_sketch/terrain_sketch/erosion.py (run_macro_erosion).
##
## Static and self-contained, like [TerrainLandforms]: Resources and a sub-seed in, a [MacroErosion.Result] out,
## no autoload and no scene tree. Gaussian filters of the prototype are running-sum box blurs ([BoxBlur]) whose
## radius matches the sigma; the pond fill is a sweeping reconstruction instead of 400 morphological passes. The
## prototype never clamps; this port finally clamps the height to the preset's depth range so the promise the
## preset makes holds.

class Result:
	extends RefCounted
	var height: TerrainGrid = null
	## Sediment thickness (m), never negative.
	var sediment: TerrainGrid = null
	## Flow accumulation (cells) of the final surface.
	var accumulation: TerrainGrid = null
	## Fans placed: x = cell i, y = cell j, z = radius (m).
	var fans: Array[Vector3] = []
	## Cells raised by pond fill.
	var ponded_cells: int = 0
	var log: PackedStringArray = PackedStringArray()
	## Milliseconds per sub-stage: incise, slump, sediment, fans, ponds, mudflats, final_slump, flow, total.
	var timings_ms: Dictionary = {}
	var elapsed_ms: float = 0.0


class Incised:
	extends RefCounted
	var height: PackedFloat32Array = PackedFloat32Array()
	var acc: PackedFloat32Array = PackedFloat32Array()


class Sediment:
	extends RefCounted
	var height: PackedFloat32Array = PackedFloat32Array()
	var thickness: PackedFloat32Array = PackedFloat32Array()


class FanSet:
	extends RefCounted
	var height: PackedFloat32Array = PackedFloat32Array()
	var deposit: PackedFloat32Array = PackedFloat32Array()
	var fans: Array[Vector3] = []


class Ponds:
	extends RefCounted
	var height: PackedFloat32Array = PackedFloat32Array()
	var fill: PackedFloat32Array = PackedFloat32Array()


## Run the whole stage on the landforms result.
static func run(landforms: TerrainLandforms.Result, preset: MapPreset, rules: TerrainRules, seed_value: int) -> Result:
	return run_grid(landforms.height, preset, rules, seed_value)


## Run the whole stage on a macro height grid.
static func run_grid(height: TerrainGrid, preset: MapPreset, rules: TerrainRules, seed_value: int) -> Result:
	var er: ErosionRules = rules.erosion
	var res: Result = Result.new()
	var nx: int = height.nx
	var nz: int = height.nz
	var cell: float = height.cell_m
	var t_all: float = Time.get_ticks_usec()
	var t: float = t_all

	var inc: Incised = incise(height.data, nx, nz, cell, er)
	var out: PackedFloat32Array = inc.height
	var max_cut: float = 0.0
	for k: int in range(out.size()):
		max_cut = maxf(max_cut, height.data[k] - out[k])
	res.log.append("incise: max cut %.1f m, max acc %.0f cells" % [max_cut, _max_of(inc.acc)])
	t = _mark(res, &"incise", t)

	out = slump(out, nx, nz, cell, er.talus_deg, er.slump_iterations, er.slump_rate)
	t = _mark(res, &"slump", t)

	var before: PackedFloat32Array = out.duplicate()
	var sr: Sediment = route_sediment(out, nx, nz, cell, er, PackedFloat32Array())
	out = sr.height
	var sed: PackedFloat32Array = sr.thickness
	var moved: float = 0.0
	for k: int in range(out.size()):
		moved += absf(out[k] - before[k])
	res.log.append("sediment: moved %.2f M m3, max deposit %.1f m" % [moved * cell * cell / 1.0e6, _max_of(sed)])
	t = _mark(res, &"sediment", t)

	var acc_now: PackedFloat32Array = FlowRouting.route(out, nx, nz, cell).acc
	var fs: FanSet = place_fans(out, nx, nz, cell, acc_now, er, seed_value)
	out = fs.height
	for k: int in range(sed.size()):
		sed[k] += fs.deposit[k]
	res.fans = fs.fans
	res.log.append("fans: %d, max apex %.1f m" % [fs.fans.size(), _max_of(fs.deposit)])
	t = _mark(res, &"fans", t)

	var pd: Ponds = pond(out, nx, nz, er)
	out = pd.height
	var filled: int = 0
	for k: int in range(sed.size()):
		sed[k] += pd.fill[k]
		if pd.fill[k] > 0.0:
			filled += 1
	res.ponded_cells = filled
	res.log.append("ponds: %d cells filled, max %.1f m" % [filled, _max_of(pd.fill)])
	t = _mark(res, &"ponds", t)

	out = mudflat_fill(out, nx, nz, cell, er)
	t = _mark(res, &"mudflats", t)

	out = slump(out, nx, nz, cell, er.final_talus_deg, er.final_slump_iterations, er.slump_rate)
	t = _mark(res, &"final_slump", t)

	# Flat-topped banks and the shallow remap may rise above the preset's shallow limit, up to the shallowest depth.
	var ceiling: float = maxf(preset.depth_shallow, -rules.shallow.shallowest_depth_m)
	for k: int in range(out.size()):
		out[k] = clampf(out[k], preset.depth_deep, ceiling)
	var acc: PackedFloat32Array = FlowRouting.route(out, nx, nz, cell).acc
	t = _mark(res, &"flow", t)

	res.height = _grid_of(out, nx, nz, cell)
	res.sediment = _grid_of(sed, nx, nz, cell)
	res.accumulation = _grid_of(acc, nx, nz, cell)
	res.elapsed_ms = (Time.get_ticks_usec() - t_all) / 1000.0
	res.timings_ms[&"total"] = res.elapsed_ms
	res.log.append("macro erosion: %.0f ms (%s)" % [res.elapsed_ms, _timing_text(res.timings_ms)])
	return res


# --- Sub-stages -------------------------------------------------------------------------------------------------

## Stream-power incision: lower each cell by k * A^m * S^n per iteration, capped, never below its receiver.
static func incise(h: PackedFloat32Array, nx: int, nz: int, cell: float, er: ErosionRules) -> Incised:
	var res: Incised = Incised.new()
	var out: PackedFloat32Array = h.duplicate()
	var acc: PackedFloat32Array = PackedFloat32Array()
	acc.resize(h.size())
	acc.fill(1.0)
	for _it: int in range(er.incise_iterations):
		var fr: FlowRouting.Result = FlowRouting.route(out, nx, nz, cell)
		acc = fr.acc
		var next: PackedFloat32Array = out.duplicate()
		for k: int in range(out.size()):
			var rk: int = fr.recv[k]
			if rk == k:
				continue
			var s: float = fr.slope[k]
			# Channels form on slopes; only cells with real drainage above them cut.
			var gentle: float = smoothstep(0.03, 0.08, s)
			var fed: float = smoothstep(25.0, 120.0, fr.acc[k])
			var cut: float = minf(er.incise_k * pow(fr.acc[k], er.incise_m) * pow(maxf(s, 0.0), er.incise_n),
					er.incise_max_cut_m) * gentle * fed
			next[k] = maxf(out[k] - cut, out[rk] + 0.05)
		out = next
	res.height = out
	res.acc = acc
	return res


## Slump material downhill wherever the drop to any of the 8 neighbours exceeds the talus angle. Mass conserving.
static func slump(h: PackedFloat32Array, nx: int, nz: int, cell: float, talus_deg: float, iterations: int,
		rate: float) -> PackedFloat32Array:
	var out: PackedFloat32Array = h.duplicate()
	var tan_t: float = tan(deg_to_rad(talus_deg))
	var pdj: PackedInt32Array = [0, 1, 1, 1]
	var pdi: PackedInt32Array = [1, 0, 1, -1]
	var pdist: PackedFloat32Array = [1.0, 1.0, 1.4142, 1.4142]
	var delta: PackedFloat32Array = PackedFloat32Array()
	delta.resize(h.size())
	for _it: int in range(iterations):
		delta.fill(0.0)
		for p: int in range(4):
			var limit: float = tan_t * cell * pdist[p]
			for j: int in range(nz - pdj[p]):
				for i: int in range(maxi(-pdi[p], 0), nx - maxi(pdi[p], 0)):
					var a: int = j * nx + i
					var b: int = (j + pdj[p]) * nx + i + pdi[p]
					var d: float = out[a] - out[b]
					var excess: float = absf(d) - limit
					if excess > 0.0:
						var mv: float = excess * rate * 0.5 * signf(d)
						delta[a] -= mv
						delta[b] += mv
		for k: int in range(out.size()):
			out[k] += delta[k]
	return out


## Transport-limited fluvial erosion and deposition along the flow graph. A cell's capacity is kc * sqrt(A) * S;
## below capacity the flow picks up material, above it the flow drops some, and on steep ground it carries on.
## Sinks keep everything they receive, so closed basins fill. Deposits are spread by a blur rescaled to keep
## their total, so the volume is conserved (to float rounding) apart from the clamp that keeps thickness non-negative.
static func route_sediment(h: PackedFloat32Array, nx: int, nz: int, cell: float, er: ErosionRules,
		sed_in: PackedFloat32Array) -> Sediment:
	var res: Sediment = Sediment.new()
	var out: PackedFloat32Array = h.duplicate()
	var thick: PackedFloat32Array = sed_in.duplicate() if sed_in.size() == h.size() else PackedFloat32Array()
	if thick.size() != h.size():
		thick.resize(h.size())
		thick.fill(0.0)
	var n: int = h.size()
	var tan_steep: float = tan(deg_to_rad(er.sediment_steep_deg))
	var radius: int = sigma_to_radius(er.deposit_spread)
	var qs: PackedFloat64Array = PackedFloat64Array()
	var dh: PackedFloat64Array = PackedFloat64Array()
	qs.resize(n)
	dh.resize(n)
	for _it: int in range(er.sediment_iterations):
		var fr: FlowRouting.Result = FlowRouting.route(out, nx, nz, cell)
		qs.fill(0.0)
		dh.fill(0.0)
		for q: int in range(n):
			var k: int = fr.order[q]
			var flow: float = qs[k]
			var rk: int = fr.recv[k]
			if rk == k:
				dh[k] += flow     # a sink: everything settles here
				continue
			var cap: float = er.sediment_capacity_k * sqrt(fr.acc[k]) * maxf(fr.slope[k], 0.0)
			if flow > cap and fr.slope[k] > tan_steep:
				qs[rk] += flow    # no resting place on a cliff: carry on down
				continue
			if flow > cap:
				var d: float = (flow - cap) * er.deposit_rate
				dh[k] += d
				flow -= d
			else:
				var e: float = minf(minf((cap - flow) * er.erode_rate, er.sediment_max_cut_m),
						maxf(out[k] - out[rk] - 0.05, 0.0) * 0.5)
				dh[k] -= e
				flow += e
			qs[rk] += flow
		var pos: PackedFloat32Array = PackedFloat32Array()
		pos.resize(n)
		for k: int in range(n):
			pos[k] = maxf(dh[k], 0.0)
		var spread: PackedFloat32Array = BoxBlur.blur(pos, nx, nz, radius)
		# The clipped window leaks at the map edge, where sinks sit; rescale so the deposits keep their total.
		var total_in: float = 0.0
		var total_out: float = 0.0
		for k: int in range(n):
			total_in += pos[k]
			total_out += spread[k]
		var keep: float = total_in / total_out if total_out > 0.0 else 1.0
		for k: int in range(n):
			var step: float = minf(dh[k], 0.0) + spread[k] * keep
			out[k] += step
			thick[k] = maxf(thick[k] + step, 0.0)
	res.height = out
	res.thickness = thick
	return res


## Sediment fans at channel mouths: where a channel with real drainage leaves steep ground for gentle ground,
## a fan opens downslope over +/- fan_spread_deg, thickest at the apex and thin at the rim, with faint ribs.
static func place_fans(h: PackedFloat32Array, nx: int, nz: int, cell: float, acc: PackedFloat32Array,
		er: ErosionRules, seed_value: int) -> FanSet:
	var res: FanSet = FanSet.new()
	res.height = h.duplicate()
	res.deposit.resize(h.size())
	res.deposit.fill(0.0)
	var sm: PackedFloat32Array = BoxBlur.blur(h, nx, nz, 2)
	var s: PackedFloat32Array = slope_deg(sm, nx, nz, cell)
	var steep_up: PackedFloat32Array = max_filter(s, nx, nz, 3)
	# Candidate mouths, strongest drainage first (a native sort of acc and index packed together).
	var keys: PackedInt64Array = PackedInt64Array()
	for k: int in range(h.size()):
		if acc[k] > er.fan_min_acc and s[k] < er.fan_flat_deg and steep_up[k] > er.fan_steep_deg:
			keys.append((int(acc[k]) << FlowRouting.INDEX_BITS) | k)
	if keys.is_empty():
		return res
	keys.sort()
	var mask: int = (1 << FlowRouting.INDEX_BITS) - 1
	var gx: PackedFloat32Array = gradient_x(sm, nx, nz, cell)
	var gz: PackedFloat32Array = gradient_z(sm, nx, nz, cell)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 104729 + 31
	var spread: float = deg_to_rad(er.fan_spread_deg)
	for q: int in range(keys.size() - 1, -1, -1):
		var k: int = keys[q] & mask
		var i: int = k % nx
		var j: int = k / nx
		var radius: float = clampf(er.fan_radius_k * sqrt(acc[k]) * cell / 10.0, er.fan_radius_range_m.x,
				er.fan_radius_range_m.y)
		var crowded: bool = false
		for f: Vector3 in res.fans:
			if Vector2(i - f.x, j - f.y).length() * cell < (radius + f.z) * 0.55:
				crowded = true
				break
		if crowded:
			continue
		# Downslope direction at the mouth, from the gradient averaged over a few cells.
		var dx: float = 0.0
		var dz: float = 0.0
		var cnt: int = 0
		for jj: int in range(maxi(j - 3, 0), mini(j + 4, nz)):
			for ii: int in range(maxi(i - 3, 0), mini(i + 4, nx)):
				dx -= gx[jj * nx + ii]
				dz -= gz[jj * nx + ii]
				cnt += 1
		dx /= cnt
		dz /= cnt
		if Vector2(dx, dz).length() < 1.0e-6:
			continue
		var ang: float = atan2(dz, dx)
		var rib_freq: float = rng.randf_range(7.0, 11.0)
		var ribs_noise: TerrainNoise = TerrainNoise.new(seed_value + res.fans.size(), 12.0, 2)
		var reach: int = int(ceil(radius / cell))
		var apex_h: float = h[k]
		for jj: int in range(maxi(j - reach, 0), mini(j + reach + 1, nz)):
			for ii: int in range(maxi(i - reach, 0), mini(i + reach + 1, nx)):
				var rx: float = (ii - i) * cell
				var rz: float = (jj - j) * cell
				var r: float = Vector2(rx, rz).length() / radius
				if r >= 1.0:
					continue
				var cidx: int = jj * nx + ii
				# Fans rest on the ground: no deposit where it rises above the apex (the fan wraps obstacles).
				if h[cidx] > apex_h + 2.0:
					continue
				var theta: float = wrapf(atan2(rz, rx) - ang, -PI, PI)
				var sector: float = 1.0 - smoothstep(spread * 0.6, spread, absf(theta))
				var body: float = pow(1.0 - r, 1.6)
				var ribs: float = 1.0 + 0.25 * cos(theta * rib_freq + ribs_noise.fbm(float(ii), float(jj)) * 2.0)
				res.deposit[cidx] = maxf(res.deposit[cidx], er.fan_apex_frac * radius * body * sector * ribs)
		res.fans.append(Vector3(i, j, radius))
		if res.fans.size() >= er.fan_max:
			break
	for k: int in range(h.size()):
		res.height[k] = h[k] + res.deposit[k]
	return res


## Fill closed depressions toward their spill level with flat sediment, leaving a hollow: each basin deeper than
## pond_leave_m rises pond_fill_frac of its depth (capped at pond_max_fill_m) to a flat level, unless it has
## fewer than pond_min_cells. The spill surface is found by sweeping reconstruction from the map edge.
static func pond(h: PackedFloat32Array, nx: int, nz: int, er: ErosionRules) -> Ponds:
	var res: Ponds = Ponds.new()
	var n: int = h.size()
	res.height = h.duplicate()
	res.fill.resize(n)
	res.fill.fill(0.0)
	var filled: PackedFloat32Array = spill_surface(h, nx, nz)
	# Label the basins (4-connected cells deeper than pond_leave_m).
	var label: PackedInt32Array = PackedInt32Array()
	label.resize(n)
	label.fill(0)
	var bottoms: PackedFloat32Array = PackedFloat32Array()
	var spills: PackedFloat32Array = PackedFloat32Array()
	var sizes: PackedInt32Array = PackedInt32Array()
	var stack: PackedInt32Array = PackedInt32Array()
	for start: int in range(n):
		if label[start] != 0 or filled[start] - h[start] <= er.pond_leave_m:
			continue
		var id: int = sizes.size() + 1
		bottoms.append(h[start])
		spills.append(filled[start])
		sizes.append(0)
		label[start] = id
		stack.append(start)
		while not stack.is_empty():
			var c: int = stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			sizes[id - 1] += 1
			bottoms[id - 1] = minf(bottoms[id - 1], h[c])
			spills[id - 1] = maxf(spills[id - 1], filled[c])
			var ci: int = c % nx
			var cj: int = c / nx
			for m: int in range(4):
				var ii: int = ci + (1 if m == 0 else (-1 if m == 1 else 0))
				var jj: int = cj + (1 if m == 2 else (-1 if m == 3 else 0))
				if ii < 0 or jj < 0 or ii >= nx or jj >= nz:
					continue
				var nb: int = jj * nx + ii
				if label[nb] == 0 and filled[nb] - h[nb] > er.pond_leave_m:
					label[nb] = id
					stack.append(nb)
	for k: int in range(n):
		var id: int = label[k]
		if id == 0 or sizes[id - 1] < er.pond_min_cells:
			continue
		var level: float = bottoms[id - 1] + minf((spills[id - 1] - bottoms[id - 1]) * er.pond_fill_frac,
				er.pond_max_fill_m)
		var f: float = maxf(level - h[k], 0.0)
		res.fill[k] = f
		res.height[k] = h[k] + f
	return res


## The level water would stand at if poured over the map: each cell's lowest spill path to the map edge. Sweeps
## in the four scan orders until nothing changes (the fixed point of filled = max(h, min of the 3x3 filled)).
static func spill_surface(h: PackedFloat32Array, nx: int, nz: int) -> PackedFloat32Array:
	var filled: PackedFloat32Array = PackedFloat32Array()
	filled.resize(h.size())
	filled.fill(_max_of(h) + 1.0)
	for i: int in range(nx):
		filled[i] = h[i]
		filled[(nz - 1) * nx + i] = h[(nz - 1) * nx + i]
	for j: int in range(nz):
		filled[j * nx] = h[j * nx]
		filled[j * nx + nx - 1] = h[j * nx + nx - 1]
	for _cycle: int in range(400):
		var changed: bool = false
		for pass_idx: int in range(4):
			var rows_down: bool = pass_idx == 0 or pass_idx == 2
			var cols_right: bool = pass_idx == 0 or pass_idx == 3
			for jr: int in range(1, nz - 1):
				var j: int = jr if rows_down else nz - 1 - jr
				for ir: int in range(1, nx - 1):
					var i: int = ir if cols_right else nx - 1 - ir
					var k: int = j * nx + i
					var cur: float = filled[k]
					if cur <= h[k]:
						continue
					var lowest: float = cur
					for m: int in range(8):
						lowest = minf(lowest, filled[(j + FlowRouting.NEIGH_DJ[m]) * nx + i + FlowRouting.NEIGH_DI[m]])
					var nv: float = maxf(h[k], lowest)
					if nv < cur:
						filled[k] = nv
						changed = true
		if not changed:
			break
	return filled


## Sediment settles on gentle low ground: relax flat cells toward a smoothed local level, strongest in basins,
## leaving slopes alone. The weight is computed once, from the slope of smoothed ground, and smoothed itself.
static func mudflat_fill(h: PackedFloat32Array, nx: int, nz: int, cell: float, er: ErosionRules) -> PackedFloat32Array:
	var out: PackedFloat32Array = h.duplicate()
	var s: PackedFloat32Array = slope_deg(BoxBlur.blur(h, nx, nz, sigma_to_radius(1.5)), nx, nz, cell)
	var w: PackedFloat32Array = PackedFloat32Array()
	w.resize(h.size())
	for k: int in range(h.size()):
		w[k] = (1.0 - smoothstep(er.mudflat_flat_deg * 0.5, er.mudflat_flat_deg * 2.5, s[k])) * er.mudflat_strength
	w = BoxBlur.blur(w, nx, nz, sigma_to_radius(2.0))
	var radius: int = sigma_to_radius(er.mudflat_basin_sigma)
	for _it: int in range(er.mudflat_iterations):
		var local: PackedFloat32Array = BoxBlur.blur(out, nx, nz, radius)
		for k: int in range(out.size()):
			# Fill upward more readily than shave: sediment comes from above.
			var target: float = local[k] if local[k] > out[k] else out[k] + (local[k] - out[k]) * 0.35
			out[k] += (target - out[k]) * w[k]
	return out


# --- Helpers ----------------------------------------------------------------------------------------------------

## Box radius whose standard deviation is closest to a Gaussian sigma (in cells).
static func sigma_to_radius(sigma: float) -> int:
	return maxi(1, int(round((sqrt(12.0 * sigma * sigma + 1.0) - 1.0) / 2.0)))


static func smoothstep(e0: float, e1: float, x: float) -> float:
	var t: float = clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Gradient along x (central differences inside, one-sided at the edges), height per metre.
static func gradient_x(h: PackedFloat32Array, nx: int, nz: int, cell: float) -> PackedFloat32Array:
	var g: PackedFloat32Array = PackedFloat32Array()
	g.resize(h.size())
	for j: int in range(nz):
		for i: int in range(nx):
			var a: int = maxi(i - 1, 0)
			var b: int = mini(i + 1, nx - 1)
			g[j * nx + i] = (h[j * nx + b] - h[j * nx + a]) / ((b - a) * cell) if b > a else 0.0
	return g


## Gradient along z, as [method gradient_x].
static func gradient_z(h: PackedFloat32Array, nx: int, nz: int, cell: float) -> PackedFloat32Array:
	var g: PackedFloat32Array = PackedFloat32Array()
	g.resize(h.size())
	for j: int in range(nz):
		var a: int = maxi(j - 1, 0)
		var b: int = mini(j + 1, nz - 1)
		for i: int in range(nx):
			g[j * nx + i] = (h[b * nx + i] - h[a * nx + i]) / ((b - a) * cell) if b > a else 0.0
	return g


## Slope in degrees from the central-difference gradient.
static func slope_deg(h: PackedFloat32Array, nx: int, nz: int, cell: float) -> PackedFloat32Array:
	var gx: PackedFloat32Array = gradient_x(h, nx, nz, cell)
	var gz: PackedFloat32Array = gradient_z(h, nx, nz, cell)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(h.size())
	for k: int in range(h.size()):
		out[k] = rad_to_deg(atan(sqrt(gx[k] * gx[k] + gz[k] * gz[k])))
	return out


## Maximum over a (2r + 1) square window, clipped at the edge (separable).
static func max_filter(src: PackedFloat32Array, nx: int, nz: int, radius: int) -> PackedFloat32Array:
	var tmp: PackedFloat32Array = src.duplicate()
	for j: int in range(nz):
		for i: int in range(nx):
			var m: float = -INF
			for ii: int in range(maxi(i - radius, 0), mini(i + radius, nx - 1) + 1):
				m = maxf(m, src[j * nx + ii])
			tmp[j * nx + i] = m
	var out: PackedFloat32Array = src.duplicate()
	for j: int in range(nz):
		for i: int in range(nx):
			var m: float = -INF
			for jj: int in range(maxi(j - radius, 0), mini(j + radius, nz - 1) + 1):
				m = maxf(m, tmp[jj * nx + i])
			out[j * nx + i] = m
	return out


static func _max_of(a: PackedFloat32Array) -> float:
	var m: float = -INF
	for v: float in a:
		m = maxf(m, v)
	return m


static func _grid_of(data: PackedFloat32Array, nx: int, nz: int, cell: float) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.create(nx, nz, cell)
	g.data = data
	return g


## Record the time since [param since] (usec) under [param name]; returns the new reference time.
static func _mark(res: Result, name: StringName, since: float) -> float:
	var now: float = Time.get_ticks_usec()
	res.timings_ms[name] = (now - since) / 1000.0
	return now


static func _timing_text(t: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for key: StringName in t:
		if key != &"total":
			parts.append("%s %.0f" % [key, t[key]])
	return ", ".join(parts)
