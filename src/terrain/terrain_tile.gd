class_name TerrainTile
extends MeshInstance3D
## One fixed tile of a [TerrainSite]: up to 64 x 64 cells of the 10 m macro grid, meshed with its edge row and
## column shared with the next tile so seams close. Normals and shading come from the whole grid, so neighbouring
## tiles agree along a seam. Collision is built on request and freed again; it exists only near a focus point.

const LAYER_EXTERIOR: int = 1 << 3
const SAND: StringName = &"floor_sand"
const ROCK: StringName = &"floor_rock"

## Cell range this tile covers, inclusive (i0..i1, j0..j1).
var i0: int = 0
var j0: int = 0
var i1: int = 0
var j1: int = 0
## World-space (x, z) rectangle the tile covers.
var rect: Rect2 = Rect2()
var body: StaticBody3D = null

var _grid: TerrainGrid = null


## Build the tile over cells starting at (p_i0, p_j0), `cells` cells to a side (fewer at the grid's far edges).
func build(grid: TerrainGrid, p_i0: int, p_j0: int, cells: int, material: Material) -> void:
	_grid = grid
	i0 = p_i0
	j0 = p_j0
	i1 = mini(p_i0 + cells, grid.nx - 1)
	j1 = mini(p_j0 + cells, grid.nz - 1)
	var a: Vector2 = grid.cell_to_world(i0, j0)
	var b: Vector2 = grid.cell_to_world(i1, j1)
	rect = Rect2(a, b - a)
	name = "Tile_%d_%d" % [i0 / maxi(cells, 1), j0 / maxi(cells, 1)]
	mesh = _build_mesh()
	material_override = material


## Horizontal distance from a world (x, z) to the tile's rectangle (0 inside).
func distance_to(x: float, z: float) -> float:
	var dx: float = maxf(maxf(rect.position.x - x, x - rect.end.x), 0.0)
	var dz: float = maxf(maxf(rect.position.y - z, z - rect.end.y), 0.0)
	return sqrt(dx * dx + dz * dz)


func has_collision() -> bool:
	return body != null


## Make the collision body (a height grid over the tile's cells) if there is none.
func enable_collision() -> void:
	if body != null:
		return
	var w: int = i1 - i0 + 1
	var d: int = j1 - j0 + 1
	if w < 2 or d < 2:
		return
	var shape: HeightMapShape3D = HeightMapShape3D.new()
	shape.map_width = w
	shape.map_depth = d
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(w * d)
	for j: int in range(d):
		for i: int in range(w):
			data[j * w + i] = _grid.get_cell(i0 + i, j0 + j) / _grid.cell_m
	shape.map_data = data
	var cs: CollisionShape3D = CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3.ONE * _grid.cell_m
	body = StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = LAYER_EXTERIOR
	body.collision_mask = 0
	body.position = Vector3(rect.get_center().x, 0.0, rect.get_center().y)
	body.add_child(cs)
	add_child(body)


func disable_collision() -> void:
	if body == null:
		return
	remove_child(body)
	body.free()
	body = null


func _build_mesh() -> ArrayMesh:
	var cols: int = i1 - i0 + 1
	var rows: int = j1 - j0 + 1
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	verts.resize(cols * rows)
	normals.resize(cols * rows)
	colors.resize(cols * rows)
	var pal: Palette = Palette.main()
	var sand: Color = pal.color(SAND)
	var rock: Color = pal.color(ROCK)
	var cell: float = _grid.cell_m
	for r: int in range(rows):
		for c: int in range(cols):
			var i: int = i0 + c
			var j: int = j0 + r
			var h: float = _grid.get_cell(i, j)
			var hl: float = _grid.get_cell(maxi(i - 1, 0), j)
			var hr: float = _grid.get_cell(mini(i + 1, _grid.nx - 1), j)
			var hd: float = _grid.get_cell(i, maxi(j - 1, 0))
			var hu: float = _grid.get_cell(i, mini(j + 1, _grid.nz - 1))
			var n: Vector3 = Vector3(hl - hr, 2.0 * cell, hd - hu).normalized()
			var k: int = r * cols + c
			var w: Vector2 = _grid.cell_to_world(i, j)
			verts[k] = Vector3(w.x, h, w.y)
			normals[k] = n
			var col: Color = sand.lerp(rock, smoothstep(0.82, 0.55, n.y))
			col.a = 1.0
			colors[k] = col
	var indices: PackedInt32Array = PackedInt32Array()
	indices.resize((cols - 1) * (rows - 1) * 6)
	var o: int = 0
	for r: int in range(rows - 1):
		for c: int in range(cols - 1):
			var a: int = r * cols + c
			var b: int = a + 1
			var d: int = a + cols
			var e: int = d + 1
			indices[o] = a
			indices[o + 1] = b
			indices[o + 2] = d
			indices[o + 3] = b
			indices[o + 4] = e
			indices[o + 5] = d
			o += 6
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var m: ArrayMesh = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
