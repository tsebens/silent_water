class_name TerrainTile
extends MeshInstance3D
## One fixed tile of a [TerrainSite]: up to 64 x 64 cells of the 10 m macro grid, meshed with its edge row and
## column shared with the next tile so seams close. Normals and shading come from the whole grid, so neighbouring
## tiles agree along a seam. Collision is built on request and freed again; it exists only near a focus point.

const LAYER_EXTERIOR: int = 1 << 3
## The tile bakes no colour: the terrain material tints the layers. CUSTOM0 holds the layer weights as four unorm bytes (mud, sand, gravel, rock; cliff rock is the rest).
## A detail tile with biomes also has a vertex colour: the biomes' tint multiplier in rgb and ripple strength in alpha
## (#2333, [BiomeGround]); without one the shader reads white, which is neutral.
const CUSTOM_FLAGS: int = Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT

## Cell range this tile covers, inclusive (i0..i1, j0..j1).
var i0: int = 0
var j0: int = 0
var i1: int = 0
var j1: int = 0
## World-space (x, z) rectangle the tile covers.
var rect: Rect2 = Rect2()
var body: StaticBody3D = null

var _grid: TerrainGrid = null
## Sampled form (detail layout): n x n heights, `_step` apart, from `_origin`. Macro-sampled until [method set_detail].
var _sampled: bool = false
var _hs: PackedFloat32Array = PackedFloat32Array()
var _rockw: PackedFloat32Array = PackedFloat32Array()
var _sed: PackedFloat32Array = PackedFloat32Array()
## Five layer weights per sample (see [TerrainLayerWeights]); empty until a detail tile arrives.
var _layers: PackedFloat32Array = PackedFloat32Array()
## [constant BiomeGround.LOOK] floats per sample; empty without biomes.
var _ground: PackedFloat32Array = PackedFloat32Array()
var _n: int = 0
var _step: float = 10.0
var _origin: Vector2 = Vector2.ZERO
var detail: bool = false
## Detail grid position, for the background fill (-1 for a plain macro tile).
var tx: int = -1
var tz: int = -1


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


## Build a tile over `n` x `n` samples `step` apart from world `origin`, heights read bilinear from the macro [param grid].
## The tile is a placeholder for a detail tile until [method set_detail].
func build_sampled(grid: TerrainGrid, p_origin: Vector2, p_n: int, p_step: float, material: Material) -> void:
	_grid = grid
	_sampled = true
	_origin = p_origin
	_n = p_n
	_step = p_step
	_hs.resize(_n * _n)
	for j: int in range(_n):
		for i: int in range(_n):
			_hs[j * _n + i] = grid.sample(_origin.x + i * _step, _origin.y + j * _step)
	_finish_sampled(material)


## Swap in a finished 2 m detail tile: its heights, mesh colours and (if present) collision.
func set_detail(t: TerrainDetailTile.Tile) -> void:
	_n = t.n
	_step = t.cell_m
	_origin = t.origin
	_hs = t.height
	_rockw = t.rock
	_sed = t.sediment
	_layers = t.layers
	_ground = t.ground
	detail = true
	var had_collision: bool = body != null
	disable_collision()
	_finish_sampled(material_override)
	if had_collision:
		enable_collision()


func _finish_sampled(material: Material) -> void:
	var span: float = (_n - 1) * _step
	rect = Rect2(_origin, Vector2(span, span))
	name = "Tile_%d_%d" % [tx, tz]
	mesh = _build_sampled_mesh()
	material_override = material


## Height at world (x, z) from this tile's own samples (bilinear, clamped to the tile).
func sampled_height(x: float, z: float) -> float:
	var fx: float = clampf((x - _origin.x) / _step, 0.0, _n - 1.0)
	var fz: float = clampf((z - _origin.y) / _step, 0.0, _n - 1.0)
	var i0: int = mini(int(floor(fx)), _n - 2)
	var j0: int = mini(int(floor(fz)), _n - 2)
	var u: float = fx - i0
	var v: float = fz - j0
	var a: float = lerpf(_hs[j0 * _n + i0], _hs[j0 * _n + i0 + 1], u)
	var b: float = lerpf(_hs[(j0 + 1) * _n + i0], _hs[(j0 + 1) * _n + i0 + 1], u)
	return lerpf(a, b, v)


## Height of this tile's drawn surface at world (x, z): on the triangle of the mesh under the point, so something
## seated there touches what is drawn. [method sampled_height] is the smooth (bilinear) height, which leaves the mesh
## by a few centimetres inside a twisted cell.
func mesh_height(x: float, z: float) -> float:
	var fx: float = clampf((x - _origin.x) / _step, 0.0, _n - 1.0)
	var fz: float = clampf((z - _origin.y) / _step, 0.0, _n - 1.0)
	var i0: int = mini(int(floor(fx)), _n - 2)
	var j0: int = mini(int(floor(fz)), _n - 2)
	return triangle_height(_hs[j0 * _n + i0], _hs[j0 * _n + i0 + 1], _hs[(j0 + 1) * _n + i0],
			_hs[(j0 + 1) * _n + i0 + 1], fx - i0, fz - j0)


## Height at (u, v) in a cell with corner heights h00 (u 0, v 0), h10, h01 and h11, split as every tile mesh splits
## its cells: along the diagonal from (1, 0) to (0, 1).
static func triangle_height(h00: float, h10: float, h01: float, h11: float, u: float, v: float) -> float:
	if u + v <= 1.0:
		return h00 + u * (h10 - h00) + v * (h01 - h00)
	return h11 + (1.0 - u) * (h01 - h11) + (1.0 - v) * (h10 - h11)


## Rock weight (0..1) and sediment thickness (m) at world (x, z) as a Vector2, bilinear on the finished detail tile.
## Only meaningful once [member detail] is true.
func sampled_surface(x: float, z: float) -> Vector2:
	var fx: float = clampf((x - _origin.x) / _step, 0.0, _n - 1.0)
	var fz: float = clampf((z - _origin.y) / _step, 0.0, _n - 1.0)
	var ci: int = mini(int(floor(fx)), _n - 2)
	var cj: int = mini(int(floor(fz)), _n - 2)
	var u: float = fx - ci
	var v: float = fz - cj
	var k: int = cj * _n + ci
	var r: float = lerpf(lerpf(_rockw[k], _rockw[k + 1], u), lerpf(_rockw[k + _n], _rockw[k + _n + 1], u), v)
	var sd: float = 0.0
	if _sed.size() == _hs.size():
		sd = lerpf(lerpf(_sed[k], _sed[k + 1], u), lerpf(_sed[k + _n], _sed[k + _n + 1], u), v)
	return Vector2(r, sd)


func _build_sampled_mesh() -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	verts.resize(_n * _n)
	normals.resize(_n * _n)
	var layers: PackedFloat32Array = PackedFloat32Array()
	layers.resize(_n * _n * TerrainLayerWeights.COUNT)
	for j: int in range(_n):
		for i: int in range(_n):
			var k: int = j * _n + i
			var hl: float = _hs[j * _n + maxi(i - 1, 0)]
			var hr: float = _hs[j * _n + mini(i + 1, _n - 1)]
			var hd: float = _hs[maxi(j - 1, 0) * _n + i]
			var hu: float = _hs[mini(j + 1, _n - 1) * _n + i]
			var n: Vector3 = Vector3(hl - hr, 2.0 * _step, hd - hu).normalized()
			verts[k] = Vector3(_origin.x + i * _step, _hs[k], _origin.y + j * _step)
			normals[k] = n
			var lw: PackedFloat32Array
			if _layers.size() == _hs.size() * TerrainLayerWeights.COUNT:
				lw = _layers.slice(k * TerrainLayerWeights.COUNT, (k + 1) * TerrainLayerWeights.COUNT)
			else:
				lw = TerrainLayerWeights.from_normal_y(n.y)
			layers[k * TerrainLayerWeights.COUNT] = lw[0]
			layers[k * TerrainLayerWeights.COUNT + 1] = lw[1]
			layers[k * TerrainLayerWeights.COUNT + 2] = lw[2]
			layers[k * TerrainLayerWeights.COUNT + 3] = lw[3]
			layers[k * TerrainLayerWeights.COUNT + 4] = lw[4]
	var indices: PackedInt32Array = PackedInt32Array()
	indices.resize((_n - 1) * (_n - 1) * 6)
	var o: int = 0
	for r: int in range(_n - 1):
		for c: int in range(_n - 1):
			var a: int = r * _n + c
			var d: int = a + _n
			indices[o] = a
			indices[o + 1] = a + 1
			indices[o + 2] = d
			indices[o + 3] = a + 1
			indices[o + 4] = d + 1
			indices[o + 5] = d
			o += 6
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_CUSTOM0] = TerrainLayerWeights.pack_all(layers, _n * _n)
	if _ground.size() == _n * _n * BiomeGround.LOOK:
		arrays[Mesh.ARRAY_COLOR] = ground_colors(_ground, _n * _n)
	var m: ArrayMesh = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, CUSTOM_FLAGS)
	return m


## Vertex colours from [param ground] ([constant BiomeGround.LOOK] floats per vertex): tint in rgb, ripple in alpha.
static func ground_colors(ground: PackedFloat32Array, count: int) -> PackedColorArray:
	var out: PackedColorArray = PackedColorArray()
	out.resize(count)
	for k: int in range(count):
		var b: int = k * BiomeGround.LOOK
		var c: Color = Color.WHITE
		c.r = ground[b]
		c.g = ground[b + 1]
		c.b = ground[b + 2]
		c.a = ground[b + 3]
		out[k] = c
	return out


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
	var w: int = _n if _sampled else i1 - i0 + 1
	var d: int = _n if _sampled else j1 - j0 + 1
	var cell: float = _step if _sampled else _grid.cell_m
	if w < 2 or d < 2:
		return
	var shape: HeightMapShape3D = HeightMapShape3D.new()
	shape.map_width = w
	shape.map_depth = d
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(w * d)
	for j: int in range(d):
		for i: int in range(w):
			data[j * w + i] = (_hs[j * w + i] if _sampled else _grid.get_cell(i0 + i, j0 + j)) / cell
	shape.map_data = data
	var cs: CollisionShape3D = CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3.ONE * cell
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
	verts.resize(cols * rows)
	normals.resize(cols * rows)
	var layers: PackedFloat32Array = PackedFloat32Array()
	layers.resize(cols * rows * TerrainLayerWeights.COUNT)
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
			var lw: PackedFloat32Array = TerrainLayerWeights.from_normal_y(n.y)
			for q: int in range(TerrainLayerWeights.COUNT):
				layers[k * TerrainLayerWeights.COUNT + q] = lw[q]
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
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_CUSTOM0] = TerrainLayerWeights.pack_all(layers, cols * rows)
	var m: ArrayMesh = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, CUSTOM_FLAGS)
	return m
