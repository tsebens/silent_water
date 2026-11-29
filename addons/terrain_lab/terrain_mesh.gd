@tool
class_name TerrainLabMesh
extends RefCounted
## Builds a mesh from a [TerrainGrid] of heights: one vertex per cell at (x_of(i), height, z_of(j)), two triangles per
## cell square, smooth normals from central differences and a depth-tint vertex colour. Pure data in, [ArrayMesh]
## out, so the editor map view and the preview scene share it.

## Palette swatches the depth tint runs between: shallowest, deepest.
const TINT_SHALLOW: StringName = &"env_teal"
const TINT_DEEP: StringName = &"env_abyss"


## Arrays in [method ArrayMesh.add_surface_from_arrays] order. `tint_shallow` and `tint_deep` default to the palette.
static func build_arrays(grid: TerrainGrid, tint_shallow: Color = Color.TRANSPARENT, tint_deep: Color = Color.TRANSPARENT) -> Array:
	var nx: int = grid.nx
	var nz: int = grid.nz
	if tint_shallow.a == 0.0:
		tint_shallow = Palette.main().color(TINT_SHALLOW)
	if tint_deep.a == 0.0:
		tint_deep = Palette.main().color(TINT_DEEP)
	var lo: float = INF
	var hi: float = -INF
	for v: float in grid.data:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	var uvs: PackedVector2Array = PackedVector2Array()
	uvs.resize(nx * nz)
	verts.resize(nx * nz)
	normals.resize(nx * nz)
	colors.resize(nx * nz)
	for j: int in nz:
		for i: int in nx:
			var k: int = grid.index(i, j)
			var h: float = grid.data[k]
			verts[k] = Vector3(grid.x_of(i), h, grid.z_of(j))
			normals[k] = normal_at(grid, i, j)
			# Pixel centres of an nx by nz overlay texture, so a one-pixel-per-cell image drapes exactly.
			uvs[k] = Vector2((i + 0.5) / nx, (j + 0.5) / nz)
			var t: float = 0.0 if hi <= lo else (hi - h) / (hi - lo)
			colors[k] = tint_shallow.lerp(tint_deep, t)
	var indices: PackedInt32Array = PackedInt32Array()
	indices.resize(maxi(nx - 1, 0) * maxi(nz - 1, 0) * 6)
	var n: int = 0
	for j: int in nz - 1:
		for i: int in nx - 1:
			var a: int = grid.index(i, j)
			var b: int = a + 1
			var c: int = a + nx
			var d: int = c + 1
			# Clockwise seen from above (+y): Godot's front face.
			for idx: int in [a, b, c, b, d, c]:
				indices[n] = idx
				n += 1
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


static func build(grid: TerrainGrid) -> ArrayMesh:
	var mesh: ArrayMesh = ArrayMesh.new()
	if grid == null or grid.nx < 2 or grid.nz < 2:
		return mesh
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, build_arrays(grid))
	return mesh


## Unit normal at cell (i, j), from central differences (one-sided at the edges).
static func normal_at(grid: TerrainGrid, i: int, j: int) -> Vector3:
	var il: int = maxi(i - 1, 0)
	var ir: int = mini(i + 1, grid.nx - 1)
	var jl: int = maxi(j - 1, 0)
	var jr: int = mini(j + 1, grid.nz - 1)
	var dx: float = (grid.get_cell(ir, j) - grid.get_cell(il, j)) / (maxf(ir - il, 1) * grid.cell_m)
	var dz: float = (grid.get_cell(i, jr) - grid.get_cell(i, jl)) / (maxf(jr - jl, 1) * grid.cell_m)
	return Vector3(-dx, 1.0, -dz).normalized()
