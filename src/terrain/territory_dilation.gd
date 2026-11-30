class_name TerritoryDilation
extends RefCounted
## Square-window dilations for the territory flood, separable (rows, then columns) like [BoxBlur]. The window is
## (2r + 1) cells wide and clipped at the grid edge. Cost is O(n * r).


## Grey dilation: each cell takes the highest value within [param radius] cells. Returns a new array.
static func dilate_max(src: PackedFloat32Array, nx: int, nz: int, radius: int) -> PackedFloat32Array:
	if radius <= 0:
		return src.duplicate()
	var tmp: PackedFloat32Array = PackedFloat32Array()
	tmp.resize(nx * nz)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(nx * nz)
	for j: int in range(nz):
		for i: int in range(nx):
			tmp[j * nx + i] = _window_max_row(src, j * nx, 1, nx, i, radius)
	for i: int in range(nx):
		for j: int in range(nz):
			out[j * nx + i] = _window_max_row(tmp, i, nx, nz, j, radius)
	return out


## Binary dilation of a 0/1 mask by the same window, clipped to the map. Returns a new array.
static func dilate_mask(mask: PackedByteArray, nx: int, nz: int, radius: int) -> PackedByteArray:
	if radius <= 0:
		return mask.duplicate()
	var f: PackedFloat32Array = PackedFloat32Array()
	f.resize(nx * nz)
	for q: int in range(nx * nz):
		f[q] = 1.0 if mask[q] != 0 else 0.0
	var d: PackedFloat32Array = dilate_max(f, nx, nz, radius)
	var out: PackedByteArray = PackedByteArray()
	out.resize(nx * nz)
	for q: int in range(nx * nz):
		out[q] = 1 if d[q] > 0.5 else 0
	return out


## Reference implementation: scans the window per cell. For tests.
static func dilate_max_naive(src: PackedFloat32Array, nx: int, nz: int, radius: int) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(nx * nz)
	for j: int in range(nz):
		for i: int in range(nx):
			var m: float = src[j * nx + i]
			for jj: int in range(maxi(j - radius, 0), mini(j + radius, nz - 1) + 1):
				for ii: int in range(maxi(i - radius, 0), mini(i + radius, nx - 1) + 1):
					m = maxf(m, src[jj * nx + ii])
			out[j * nx + i] = m
	return out


## Max of the clipped window around [param k] on a line starting at [param start] with [param step] between cells.
## A plain scan: the window is small (a few cells), so this beats a deque in GDScript.
static func _window_max_row(a: PackedFloat32Array, start: int, step: int, n: int, k: int, radius: int) -> float:
	var m: float = a[start + k * step]
	for t: int in range(maxi(k - radius, 0), mini(k + radius, n - 1) + 1):
		m = maxf(m, a[start + t * step])
	return m
