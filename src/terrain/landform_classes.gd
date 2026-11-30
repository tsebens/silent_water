class_name LandformClasses
extends RefCounted
## Landform class map, on the 10 m grid: one byte per cell, one of the ten classes below (geomorphon-style).
## From each cell, in each of eight directions, look out to [member LandformClassRules.scale_m] and take the highest
## and lowest line-of-sight elevation angle. Their mean says whether that direction is higher (+), lower (-) or level
## (0) than the cell, within [member LandformClassRules.flat_deg]. The counts of + and - directions pick the class.
## A direction that leaves the grid at once is level. Not the published geomorphon lookup table, a simplification of it.
##
## Static, self-contained and deterministic: a height grid and rules in, a [LandformClasses.Result] out; no seed needed.

const FLAT: int = 0
const PEAK: int = 1
const RIDGE: int = 2
const SHOULDER: int = 3
const SPUR: int = 4
const SLOPE: int = 5
const HOLLOW: int = 6
const FOOTSLOPE: int = 7
const VALLEY: int = 8
const PIT: int = 9
const COUNT: int = 10
const NAMES: Array[StringName] = [&"flat", &"peak", &"ridge", &"shoulder", &"spur", &"slope", &"hollow", &"footslope",
		&"valley", &"pit"]

const _DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0),
		Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]


class Result:
	extends RefCounted
	## One byte per cell, row-major as [TerrainGrid]; a class id from [LandformClasses].
	var classes: PackedByteArray = PackedByteArray()
	var nx: int = 0
	var nz: int = 0
	var log: PackedStringArray = PackedStringArray()
	var elapsed_ms: int = 0

	func class_at(i: int, j: int) -> int:
		return classes[j * nx + i]


static func run(height: TerrainGrid, rules: LandformClassRules) -> Result:
	var t0: int = Time.get_ticks_msec()
	var res: Result = Result.new()
	res.nx = height.nx
	res.nz = height.nz
	res.classes.resize(height.size())
	var steps: int = maxi(1, int(round(rules.scale_m / height.cell_m)))
	var data: PackedFloat32Array = height.data
	var nx: int = height.nx
	var nz: int = height.nz
	# Horizontal distance of step k along an axis direction and along a diagonal.
	var dist_axis: PackedFloat32Array = PackedFloat32Array()
	var dist_diag: PackedFloat32Array = PackedFloat32Array()
	for k: int in range(steps + 1):
		dist_axis.append(k * height.cell_m)
		dist_diag.append(k * height.cell_m * sqrt(2.0))
	var counts: PackedInt32Array = PackedInt32Array()
	counts.resize(COUNT)
	for j: int in range(nz):
		for i: int in range(nx):
			var z0: float = data[j * nx + i]
			var plus: int = 0
			var minus: int = 0
			for d: int in range(8):
				var dir: Vector2i = _DIRS[d]
				var dist: PackedFloat32Array = dist_diag if (dir.x != 0 and dir.y != 0) else dist_axis
				var hi: float = -INF
				var lo: float = INF
				var ci: int = i
				var cj: int = j
				for k: int in range(1, steps + 1):
					ci += dir.x
					cj += dir.y
					if ci < 0 or cj < 0 or ci >= nx or cj >= nz:
						break
					var ang: float = rad_to_deg(atan2(data[cj * nx + ci] - z0, dist[k]))
					hi = maxf(hi, ang)
					lo = minf(lo, ang)
				if hi == -INF:
					continue
				var mean: float = (hi + lo) * 0.5
				if mean > rules.flat_deg:
					plus += 1
				elif mean < -rules.flat_deg:
					minus += 1
			var c: int = classify(plus, minus)
			res.classes[j * nx + i] = c
			counts[c] += 1
	var parts: PackedStringArray = PackedStringArray()
	for c: int in range(COUNT):
		parts.append("%s %d" % [NAMES[c], counts[c]])
	res.elapsed_ms = Time.get_ticks_msec() - t0
	res.log.append("landform classes: scale %d cells, flat %.1f deg, %s, %d ms" % [steps, rules.flat_deg,
			", ".join(parts), res.elapsed_ms])
	return res


## The class for [param plus] directions higher and [param minus] lower than the cell (of eight).
static func classify(plus: int, minus: int) -> int:
	if plus + minus <= 2:
		return FLAT
	if plus == 0 and minus >= 7:
		return PEAK
	if minus == 0 and plus >= 7:
		return PIT
	if plus <= 1 and minus >= 6:
		return RIDGE
	if minus <= 1 and plus >= 6:
		return VALLEY
	if minus > plus:
		if minus >= 5 and plus <= 3:
			return SPUR
		if minus >= 3 and plus <= 2:
			return SHOULDER
		return SLOPE
	if plus > minus:
		if plus >= 5 and minus <= 3:
			return HOLLOW
		if plus >= 3 and minus <= 2:
			return FOOTSLOPE
	return SLOPE
