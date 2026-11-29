class_name TerrainSite
extends Node3D
## The dive site built from a generator [TerrainOutput] with macro data only. The 10 m height grid is cut into fixed
## tiles ([member tile_cells] cells a side), each its own [TerrainTile] mesh on the world role material (#879).
##
## - Culling: a tile is visible only while its rectangle is within [member fog_distance] + [member fog_margin] of the
##   viewer; past that the fog has swallowed it.
## - Collision: only tiles within [member collision_range] of a focus point (the sub, the apex) have a body.
## - Queries: [method height_at], [method start_point], [method apex_seed_point], [method in_territory],
##   [method placement].
##
## Deterministic: built from the output record, which is deterministic from the terrain sub-seed. Nothing is synced;
## every peer builds its own copy. Joins the `terrain_site` group.

## Distance (m) at which the water fog hides the ground completely.
@export var fog_distance: float = 400.0
## Extra metres past the fog before a tile is hidden.
@export var fog_margin: float = 40.0
## Tiles whose rectangle is within this of a focus point get collision.
@export var collision_range: float = 150.0
@export var tile_cells: int = 64
@export_range(0.0, 1.0) var roughness: float = 0.95

var output: TerrainOutput = null
var tiles: Array[TerrainTile] = []

var _material: WorldRoleMaterial = null


func _ready() -> void:
	add_to_group(&"terrain_site")


## Build every tile from [param out]. Safe to call again to rebuild.
func build(out: TerrainOutput, p_tile_cells: int = 0) -> void:
	clear()
	output = out
	if p_tile_cells > 0:
		tile_cells = p_tile_cells
	if out == null or out.height == null:
		return
	_material = WorldRoleMaterial.make(&"", roughness)
	_material.vertex_color = true
	var g: TerrainGrid = out.height
	for j0: int in range(0, g.nz - 1, tile_cells):
		for i0: int in range(0, g.nx - 1, tile_cells):
			var t: TerrainTile = TerrainTile.new()
			t.build(g, i0, j0, tile_cells, _material)
			add_child(t)
			tiles.append(t)
	WorldRoleMaterial.mark_world(self)


func clear() -> void:
	for t: TerrainTile in tiles:
		remove_child(t)
		t.free()
	tiles.clear()


## Show the tiles near [param view_pos] and give the tiles near each focus point collision.
func update_focus(view_pos: Vector3, focus_points: Array[Vector3]) -> void:
	var limit: float = fog_distance + fog_margin
	for t: TerrainTile in tiles:
		t.visible = t.distance_to(view_pos.x, view_pos.z) <= limit
		var near: bool = false
		for f: Vector3 in focus_points:
			if t.distance_to(f.x, f.z) <= collision_range:
				near = true
				break
		if near:
			t.enable_collision()
		else:
			t.disable_collision()


func visible_tile_count() -> int:
	var n: int = 0
	for t: TerrainTile in tiles:
		if t.visible:
			n += 1
	return n


func collision_tile_count() -> int:
	var n: int = 0
	for t: TerrainTile in tiles:
		if t.has_collision():
			n += 1
	return n


## Ground height (world y) at (x, z), bilinear on the macro grid.
func height_at(x: float, z: float) -> float:
	return output.height.sample(x, z)


## World position of the start point, on the ground.
func start_point() -> Vector3:
	return Vector3(output.start.x, output.start.z, output.start.y)


## World position of the apex territory's seed, on the ground.
func apex_seed_point() -> Vector3:
	return Vector3(output.apex_seed.x, output.apex_seed.z, output.apex_seed.y)


func in_territory(x: float, z: float) -> bool:
	var c: Vector2i = output.height.world_to_cell(x, z)
	return output.territory[c.y * output.height.nx + c.x] != 0


## The [TerrainPlacement.Placed] for a station id, or null.
func placement(id: StringName) -> TerrainPlacement.Placed:
	return output.placements.get(id) as TerrainPlacement.Placed
