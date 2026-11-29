class_name TerrainGrid
extends RefCounted
## A regular grid of floats over the map, centred on the origin: [member nx] by [member nz] cells, cell (0, 0)
## at (-width/2, -length/2). Row-major: index = j * nx + i, where i runs along x and j along z.

var nx: int = 0
var nz: int = 0
var cell_m: float = 10.0
var data: PackedFloat32Array = PackedFloat32Array()


static func create(p_nx: int, p_nz: int, p_cell_m: float, fill: float = 0.0) -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.new()
	g.nx = p_nx
	g.nz = p_nz
	g.cell_m = p_cell_m
	g.data.resize(p_nx * p_nz)
	g.data.fill(fill)
	return g


## A grid for the preset's macro cells.
static func for_preset(preset: MapPreset, fill: float = 0.0) -> TerrainGrid:
	return create(preset.nx(), preset.nz(), preset.cell_m, fill)


func size() -> int:
	return nx * nz


func width_m() -> float:
	return (nx - 1) * cell_m


func length_m() -> float:
	return (nz - 1) * cell_m


func index(i: int, j: int) -> int:
	return j * nx + i


func in_bounds(i: int, j: int) -> bool:
	return i >= 0 and j >= 0 and i < nx and j < nz


func get_cell(i: int, j: int) -> float:
	return data[j * nx + i]


func set_cell(i: int, j: int, v: float) -> void:
	data[j * nx + i] = v


## World x of column i.
func x_of(i: int) -> float:
	return -width_m() / 2.0 + i * cell_m


## World z of row j.
func z_of(j: int) -> float:
	return -length_m() / 2.0 + j * cell_m


## World (x, z) of cell (i, j).
func cell_to_world(i: int, j: int) -> Vector2:
	return Vector2(x_of(i), z_of(j))


## Nearest cell (i, j) to a world (x, z), clamped to the grid.
func world_to_cell(x: float, z: float) -> Vector2i:
	var i: int = clampi(int(round((x + width_m() / 2.0) / cell_m)), 0, nx - 1)
	var j: int = clampi(int(round((z + length_m() / 2.0) / cell_m)), 0, nz - 1)
	return Vector2i(i, j)


## Bilinear sample at a world (x, z); positions outside the grid clamp to its edge.
func sample(x: float, z: float) -> float:
	var fx: float = clampf((x + width_m() / 2.0) / cell_m, 0.0, nx - 1.0)
	var fz: float = clampf((z + length_m() / 2.0) / cell_m, 0.0, nz - 1.0)
	var i0: int = mini(int(floor(fx)), nx - 2) if nx > 1 else 0
	var j0: int = mini(int(floor(fz)), nz - 2) if nz > 1 else 0
	var i1: int = mini(i0 + 1, nx - 1)
	var j1: int = mini(j0 + 1, nz - 1)
	var tx: float = fx - i0
	var tz: float = fz - j0
	var a: float = lerpf(get_cell(i0, j0), get_cell(i1, j0), tx)
	var b: float = lerpf(get_cell(i0, j1), get_cell(i1, j1), tx)
	return lerpf(a, b, tz)


func duplicate_grid() -> TerrainGrid:
	var g: TerrainGrid = TerrainGrid.new()
	g.nx = nx
	g.nz = nz
	g.cell_m = cell_m
	g.data = data.duplicate()
	return g
