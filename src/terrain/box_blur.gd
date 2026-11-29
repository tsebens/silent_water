class_name BoxBlur
extends RefCounted
## Box blur by running sums: cost independent of the radius. The window is (2r + 1) cells wide and clipped at
## the grid edge, and each output is the mean of the cells actually inside it, so edges are not darkened.
## Separable (rows, then columns), which equals the clipped 2D window mean exactly.


## Blur a row-major nx by nz array; returns a new array. A radius of 0 or less returns a copy.
static func blur(src: PackedFloat32Array, nx: int, nz: int, radius: int) -> PackedFloat32Array:
	if radius <= 0:
		return src.duplicate()
	var tmp: PackedFloat32Array = PackedFloat32Array()
	tmp.resize(nx * nz)
	var line: PackedFloat32Array = PackedFloat32Array()
	line.resize(maxi(nx, nz))
	var out_line: PackedFloat32Array = PackedFloat32Array()
	out_line.resize(maxi(nx, nz))
	for j: int in range(nz):
		for i: int in range(nx):
			line[i] = src[j * nx + i]
		_blur_line(line, nx, radius, out_line)
		for i: int in range(nx):
			tmp[j * nx + i] = out_line[i]
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(nx * nz)
	for i: int in range(nx):
		for j: int in range(nz):
			line[j] = tmp[j * nx + i]
		_blur_line(line, nz, radius, out_line)
		for j: int in range(nz):
			out[j * nx + i] = out_line[j]
	return out


## Blur a grid in place of a new grid of the same shape.
static func blur_grid(grid: TerrainGrid, radius: int) -> TerrainGrid:
	var out: TerrainGrid = TerrainGrid.create(grid.nx, grid.nz, grid.cell_m)
	out.data = blur(grid.data, grid.nx, grid.nz, radius)
	return out


## Reference implementation: sums the window per cell. For tests.
static func blur_naive(src: PackedFloat32Array, nx: int, nz: int, radius: int) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(nx * nz)
	for j: int in range(nz):
		for i: int in range(nx):
			var total: float = 0.0
			var count: int = 0
			for jj: int in range(maxi(j - radius, 0), mini(j + radius, nz - 1) + 1):
				for ii: int in range(maxi(i - radius, 0), mini(i + radius, nx - 1) + 1):
					total += src[jj * nx + ii]
					count += 1
			out[j * nx + i] = total / count
	return out


static func _blur_line(line: PackedFloat32Array, n: int, radius: int, out: PackedFloat32Array) -> void:
	var total: float = 0.0
	for k: int in range(mini(radius, n - 1) + 1):
		total += line[k]
	for k: int in range(n):
		var lo: int = maxi(k - radius, 0)
		var hi: int = mini(k + radius, n - 1)
		out[k] = total / (hi - lo + 1)
		if k + radius + 1 < n:
			total += line[k + radius + 1]
		if k - radius >= 0:
			total -= line[k - radius]
