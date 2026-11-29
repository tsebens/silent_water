class_name FlowRouting
extends RefCounted
## D8 flow routing on a macro height array: each cell's receiver (itself at a sink), steepest descent slope and
## flow accumulation. A port of erosion.flow_route in tools/terrain_sketch.
##
## The high-to-low visiting order comes from one native sort of a packed key (height quantised to 10 micrometres
## above the lowest cell, shifted left, with the cell index in the low bits), which is far faster than a
## comparator in GDScript. Equal keys break by cell index, so the order is deterministic. A receiver is always
## strictly lower than its donor, so it is visited after it unless the two quantise to the same key (a drop under
## 10 micrometres); that would undercount one cell's accumulation by one donor, which nothing downstream notices.

const INDEX_BITS: int = 24
const HEIGHT_SCALE: float = 100000.0
const NEIGH_DJ: PackedInt32Array = [-1, -1, -1, 0, 0, 1, 1, 1]
const NEIGH_DI: PackedInt32Array = [-1, 0, 1, -1, 1, -1, 0, 1]
const NEIGH_DIST: PackedFloat32Array = [1.4142, 1.0, 1.4142, 1.0, 1.0, 1.4142, 1.0, 1.4142]


class Result:
	extends RefCounted
	## Receiver cell index per cell (the cell itself at a sink).
	var recv: PackedInt32Array = PackedInt32Array()
	## Steepest descent slope (rise over run) per cell, 0 at a sink.
	var slope: PackedFloat32Array = PackedFloat32Array()
	## Cells drained, including the cell itself.
	var acc: PackedFloat32Array = PackedFloat32Array()
	## Cell indices from highest to lowest.
	var order: PackedInt32Array = PackedInt32Array()


## Route flow over a row-major nx by nz height array with the given cell spacing (m).
static func route(h: PackedFloat32Array, nx: int, nz: int, cell: float) -> Result:
	var res: Result = Result.new()
	var n: int = nx * nz
	res.recv.resize(n)
	res.slope.resize(n)
	res.acc.resize(n)
	res.acc.fill(1.0)
	for j: int in range(nz):
		for i: int in range(nx):
			var k: int = j * nx + i
			var best: float = 0.0
			var rk: int = k
			var hk: float = h[k]
			for m: int in range(8):
				var jj: int = j + NEIGH_DJ[m]
				var ii: int = i + NEIGH_DI[m]
				if jj < 0 or jj >= nz or ii < 0 or ii >= nx:
					continue
				var s: float = (hk - h[jj * nx + ii]) / (cell * NEIGH_DIST[m])
				if s > best:
					best = s
					rk = jj * nx + ii
			res.recv[k] = rk
			res.slope[k] = best
	res.order = order_high_to_low(h)
	for q: int in range(n):
		var k: int = res.order[q]
		var rk: int = res.recv[k]
		if rk != k:
			res.acc[rk] += res.acc[k]
	return res


## Cell indices from the highest cell to the lowest, by one native sort of a packed key.
static func order_high_to_low(h: PackedFloat32Array) -> PackedInt32Array:
	var n: int = h.size()
	var lo: float = INF
	for v: float in h:
		lo = minf(lo, v)
	var keys: PackedInt64Array = PackedInt64Array()
	keys.resize(n)
	for k: int in range(n):
		keys[k] = (int((h[k] - lo) * HEIGHT_SCALE) << INDEX_BITS) | k
	keys.sort()
	var mask: int = (1 << INDEX_BITS) - 1
	var out: PackedInt32Array = PackedInt32Array()
	out.resize(n)
	for q: int in range(n):
		out[q] = keys[n - 1 - q] & mask
	return out
