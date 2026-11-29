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

## Every tile of the detail layout has been filled in (see [method begin_detail]).
signal detail_complete
## The tiles around the start are finished; the dive may begin.
signal start_ready

var output: TerrainOutput = null
var tiles: Array[TerrainTile] = []

var _material: WorldRoleMaterial = null
var _scheduler: TerrainTileScheduler = null
var _detail_tiles: Dictionary = {}
var _preset: MapPreset = null
var _detail_done: bool = false


func _ready() -> void:
	add_to_group(&"terrain_site")


func _exit_tree() -> void:
	if _scheduler != null:
		_scheduler.drain()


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


## Re-tile the site on the detail grid and fill it in on the worker pool, nearest the start first. Tiles start as
## the macro ground (so [method height_at] is the macro height) and switch to their 2 m detail as each finishes.
## [signal start_ready] fires when the tiles around the start are done. Needs [member output] from [method build].
func begin_detail(stations: StationList, preset: MapPreset, rules: TerrainRules, seed_value: int,
		start_radius: float = 200.0) -> void:
	if output == null or output.height == null:
		return
	var out: TerrainOutput = output
	clear()
	output = out
	_preset = preset
	_detail_done = false
	var counts: Vector2i = TerrainDetailTile.tile_counts(preset)
	var n: int = preset.tile_cells + 1
	for tz: int in range(counts.y):
		for tx: int in range(counts.x):
			var t: TerrainTile = TerrainTile.new()
			t.tx = tx
			t.tz = tz
			t.build_sampled(out.height, TerrainDetailTile.tile_origin(preset, tx, tz), n, preset.detail_cell_m, _material)
			add_child(t)
			tiles.append(t)
			_detail_tiles[Vector2i(tx, tz)] = t
	WorldRoleMaterial.mark_world(self)
	_scheduler = TerrainTileScheduler.new(out, stations, preset, rules, seed_value, start_radius)
	_scheduler.tile_finished.connect(_on_detail_tile)
	_scheduler.start_ready.connect(start_ready.emit)
	_scheduler.begin()
	set_process(true)


## Block until every detail tile is in (tests, loading screens).
func finish_detail() -> void:
	if _scheduler != null:
		_scheduler.wait_all()
		_check_done()


func detail_progress() -> Vector2i:
	if _scheduler == null:
		return Vector2i.ZERO
	return Vector2i(_scheduler.finished_count(), _scheduler.tile_total())


func is_start_ready() -> bool:
	return _scheduler != null and _scheduler.is_start_ready()


func _process(_delta: float) -> void:
	if _scheduler == null:
		set_process(false)
		return
	_scheduler.poll()
	_check_done()


func _on_detail_tile(tx: int, tz: int, tile: TerrainDetailTile.Tile) -> void:
	var t: TerrainTile = _detail_tiles.get(Vector2i(tx, tz)) as TerrainTile
	if t != null:
		t.set_detail(tile)


func _check_done() -> void:
	if _scheduler != null and _scheduler.is_done() and not _detail_done:
		_detail_done = true
		set_process(false)
		detail_complete.emit()


func clear() -> void:
	if _scheduler != null:
		_scheduler.drain()
		_scheduler = null
	_detail_tiles.clear()
	_preset = null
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


## Ground height (world y) at (x, z): bilinear on the 2 m tile where it has finished, else on the macro grid.
func height_at(x: float, z: float) -> float:
	if _preset != null and not _detail_tiles.is_empty():
		var span: float = _preset.tile_cells * _preset.detail_cell_m
		var o: Vector2 = TerrainDetailTile.tile_origin(_preset, 0, 0)
		var t: TerrainTile = _detail_tiles.get(Vector2i(floori((x - o.x) / span), floori((z - o.y) / span))) as TerrainTile
		if t != null and t.detail:
			return t.sampled_height(x, z)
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
