class_name TerrainSite
extends Node3D
## The dive site built from a generator [TerrainOutput] with macro data only. The 10 m height grid is cut into fixed
## tiles ([member tile_cells] cells a side), each its own [TerrainTile] mesh on the [TerrainMaterial] (#879, #1173).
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
## Scales the terrain layers' roughness; 1 is as authored ([TerrainMaterial]).
@export_range(0.0, 2.0) var roughness_scale: float = 1.0
## The rock formations (M36.5): built near the focus, with collision near each focus point ([RockFormationStream]).
## Off when false.
@export var show_formations: bool = true
## Tiles whose rectangle is within this of the first focus point (the sub) are decorated (#1165), except for entries with their own [member DecorationDef.draw_radius]. 0 turns it off.
@export var decoration_radius: float = 100.0
## Most spawner creatures (groups) active near the sub, nearest first; the rest are parked, hidden and not simulated (#1734). 0 means no limit.
@export var creature_budget: int = 24
## Most milliseconds of one frame spent creating detail tile nodes and macro meshes after [method begin_detail] (#1805). At least one tile is made per frame.
@export var tile_build_budget_ms: float = 4.0

## Every tile of the detail layout has been filled in (see [method begin_detail]).
signal detail_complete
## The tiles around the start are finished; the dive may begin.
signal start_ready
## A detail tile has just replaced its macro ground; [param area] is its world (x, z) rectangle. Things seated on the
## ground (cables, markers) re-seat themselves.
signal detail_tile_applied(area: Rect2)

var output: TerrainOutput = null
var tiles: Array[TerrainTile] = []

var _material: TerrainMaterial = null
var _scheduler: TerrainTileScheduler = null
var _detail_tiles: Dictionary = {}
var _preset: MapPreset = null
var _detail_done: bool = false
## How many tiles of the scheduler's order exist so far.
var _created: int = 0
var _map_mesh: ArrayMesh = null
var _macro_rock: PackedFloat32Array = PackedFloat32Array()
## Entries to place; loaded from the default folder on first use unless set before then.
var decoration_registry: DecorationRegistry = null
## TerrainTile -> DecoratorTile for the decorated tiles.
var _decorated: Dictionary = {}
## TerrainTile -> {task: int, result: Array} for tiles being placed on the worker pool.
var _pending: Dictionary = {}
var _prop_cache: Dictionary = {}
## TerrainTile -> how many registry entries its decoration was placed with.
var _decorated_count: Dictionary = {}
## The rock formations, streamed near the focus.
var formations: RockFormationStream = null


func _ready() -> void:
	add_to_group(&"terrain_site")


func _exit_tree() -> void:
	_drain_decoration()


func _notification(what: int) -> void:
	# A site freed outside the tree never gets _exit_tree; its placement jobs must still finish first.
	if what == NOTIFICATION_PREDELETE:
		_drain_decoration()


## Wait out the worker jobs of every site in [param tree]. Call it before [method SceneTree.quit]: the engine stops its
## script threads before the scene tree's exit notifications run, so a job still running then (a formation's carve
## can take many seconds) aborts the engine.
static func drain_all(tree: SceneTree) -> void:
	for n: Node in tree.get_nodes_in_group(&"terrain_site"):
		(n as TerrainSite)._drain_decoration()


## A placement job still running on a worker thread must not outlive the site (aborts the engine at exit).
func _drain_decoration() -> void:
	for t: TerrainTile in _pending.keys():
		_finish_decoration(t, false)
	if _scheduler != null:
		_scheduler.drain()
	if formations != null:
		formations.drain()


## Build every tile from [param out]. Safe to call again to rebuild.
func build(out: TerrainOutput, p_tile_cells: int = 0) -> void:
	clear()
	output = out
	if p_tile_cells > 0:
		tile_cells = p_tile_cells
	if out == null or out.height == null:
		return
	_material = TerrainMaterial.make(roughness_scale)
	var g: TerrainGrid = out.height
	for j0: int in range(0, g.nz - 1, tile_cells):
		for i0: int in range(0, g.nx - 1, tile_cells):
			var t: TerrainTile = TerrainTile.new()
			t.build(g, i0, j0, tile_cells, _material)
			add_child(t)
			tiles.append(t)
	_restore_formations(out, null)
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
	_restore_formations(out, rules.formation.carve_style() if rules != null and rules.formation != null else null)
	_preset = preset
	_detail_done = false
	_created = 0
	WorldRoleMaterial.mark_world(self)
	_scheduler = TerrainTileScheduler.new(out, stations, preset, rules, seed_value, start_radius)
	_scheduler.biome_tints = biome_tints(Palette.main())
	_scheduler.tile_finished.connect(_on_detail_tile)
	_scheduler.start_ready.connect(start_ready.emit)
	_scheduler.begin(false)
	set_process(true)


## Create detail tiles nearest the start first until [param budget_ms] is spent (always at least one), queueing each
## tile's job as it exists. Returns how many were created.
func build_tiles(budget_ms: float) -> int:
	if _scheduler == null:
		return 0
	var total: int = _scheduler.order.size()
	var t0: int = Time.get_ticks_usec()
	var made: int = 0
	while _created < total:
		_create_tile(_scheduler.order[_created])
		_created += 1
		_scheduler.queue_next()
		made += 1
		if (Time.get_ticks_usec() - t0) / 1000.0 >= budget_ms:
			break
	return made


func _create_tile(c: Vector2i) -> void:
	var t: TerrainTile = TerrainTile.new()
	t.tx = c.x
	t.tz = c.y
	t.build_sampled(output.height, TerrainDetailTile.tile_origin(_preset, c.x, c.y), _preset.tile_cells + 1,
			_preset.detail_cell_m, _material)
	add_child(t)
	WorldRoleMaterial.mark_world(t)
	tiles.append(t)
	_detail_tiles[c] = t


## Tiles created so far.
func created_tile_count() -> int:
	return _created


## Block until every detail tile is in (tests, loading screens).
func finish_detail() -> void:
	if _scheduler != null:
		build_tiles(INF)
		_scheduler.wait_all()
		_check_done()


func detail_progress() -> Vector2i:
	if _scheduler == null:
		return Vector2i.ZERO
	return Vector2i(_scheduler.finished_count(), _scheduler.tile_total())


## (start-area tiles finished, start-area tiles): the part of the detail fill a loading screen waits for.
func start_progress() -> Vector2i:
	if _scheduler == null:
		return Vector2i.ZERO
	return Vector2i(_scheduler.start_released(), _scheduler.start_count)


func is_start_ready() -> bool:
	return _scheduler != null and _scheduler.is_start_ready()


func _process(_delta: float) -> void:
	if _scheduler == null:
		set_process(false)
		return
	step()


## One frame of the detail fill: create tiles within [member tile_build_budget_ms], apply the finished ones. The site
## calls it each frame; an owner whose site gets no frames (the Terrain Lab's map view, in the editor) calls it itself.
func step() -> void:
	if _scheduler == null:
		return
	build_tiles(tile_build_budget_ms)
	_scheduler.poll()
	_check_done()


func _on_detail_tile(tx: int, tz: int, tile: TerrainDetailTile.Tile) -> void:
	var t: TerrainTile = _detail_tiles.get(Vector2i(tx, tz)) as TerrainTile
	if t != null:
		t.set_detail(tile)
		for dt: TerrainTile in _decorated:
			if dt.rect.intersects(t.rect):
				(_decorated[dt] as DecoratorTile).reseat(height_at)
		detail_tile_applied.emit(t.rect)


func _check_done() -> void:
	if _scheduler != null and _scheduler.is_done() and not _detail_done:
		_detail_done = true
		set_process(false)
		detail_complete.emit()


func clear() -> void:
	_clear_decoration()
	if formations != null:
		formations.clear()
		remove_child(formations)
		formations.free()
		formations = null
	if _scheduler != null:
		_scheduler.drain()
		_scheduler = null
	_detail_tiles.clear()
	_created = 0
	_preset = null
	_map_mesh = null
	_macro_rock = PackedFloat32Array()
	for t: TerrainTile in tiles:
		remove_child(t)
		t.free()
	tiles.clear()


## A new formation stream for [param out] after [method clear] (which frees it), carving in [param style].
func _restore_formations(out: TerrainOutput, style: RockCarveStyle) -> void:
	formations = RockFormationStream.new()
	formations.name = "Formations"
	formations.collision_range = collision_range
	add_child(formations)
	formations.setup(out, style)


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
	if formations != null:
		if show_formations:
			formations.collision_range = collision_range
			formations.update_focus(focus_points)
		elif formations.built_count() > 0 or formations.pending_count() > 0:
			formations.setup(output, formations.style)
	if not focus_points.is_empty():
		_update_decoration(focus_points[0])
		apply_creature_budget(focus_points[0])


## Park all but the nearest [member creature_budget] spawners of the decorated tiles, ranked from [param focus]. Returns how many are active.
func apply_creature_budget(focus: Vector3) -> int:
	var all: Array[Node3D] = []
	for t: TerrainTile in _decorated:
		all.append_array((_decorated[t] as DecoratorTile).spawners)
	return CreatureBudget.apply(all, focus, creature_budget)


## Apply the decoration tiles the worker pool has finished. Returns how many were applied.
func poll_decoration() -> int:
	var applied: int = 0
	for t: TerrainTile in _pending.keys():
		var job: Dictionary = _pending[t]
		if WorkerThreadPool.is_task_completed(job.task):
			_finish_decoration(t)
			applied += 1
	return applied


## Block until every queued decoration tile is applied (tests).
func finish_decoration() -> void:
	for t: TerrainTile in _pending.keys():
		_finish_decoration(t)


## Block until the formations queued near the focus are built and added (shots and tests).
func finish_formations() -> void:
	if formations != null:
		formations.finish()


func decorated_tile_count() -> int:
	return _decorated.size()


## The [DecoratorTile] of a terrain tile, or null if it is not decorated.
func decoration_of(t: TerrainTile) -> DecoratorTile:
	return _decorated.get(t) as DecoratorTile


## The registry entries whose draw radius reaches a tile [param dist] metres from the focus.
func _entries_within(dist: float) -> Array[DecorationDef]:
	var list: Array[DecorationDef] = []
	for d: DecorationDef in decoration_registry.entries():
		if dist <= d.radius_or(decoration_radius):
			list.append(d)
	return list


## The farthest any entry is drawn: the site radius or the largest per-entry draw radius.
func _max_decoration_radius() -> float:
	var r: float = decoration_radius
	for d: DecorationDef in decoration_registry.entries():
		r = maxf(r, d.draw_radius)
	return r


func _update_decoration(focus: Vector3) -> void:
	if output == null:
		return
	if decoration_radius <= 0.0:
		# Turned off: whatever was placed goes (the Terrain Lab preview's B key, #2390).
		if not _decorated.is_empty() or not _pending.is_empty():
			_clear_decoration()
		return
	if decoration_registry == null:
		decoration_registry = DecorationRegistry.load_dir()
	var max_r: float = _max_decoration_radius()
	for t: TerrainTile in tiles:
		var dist: float = t.distance_to(focus.x, focus.z)
		if dist > max_r:
			if _pending.has(t):
				_finish_decoration(t, false)
			if _decorated.has(t):
				(_decorated[t] as DecoratorTile).free()
				_decorated.erase(t)
				_decorated_count.erase(t)
			continue
		var defs: Array[DecorationDef] = _entries_within(dist)
		# Entries are added as the radius grows, so the count names the set.
		var n: int = defs.size()
		if _pending.has(t):
			if _pending[t].count == n:
				continue
			_finish_decoration(t, false)
		if _decorated.has(t):
			if _decorated_count[t] == n:
				continue
			(_decorated[t] as DecoratorTile).free()
			_decorated.erase(t)
			_decorated_count.erase(t)
		var result: Array = []
		_pending[t] = {"task": WorkerThreadPool.add_task(_place_job.bind(t.rect, result, defs), false, "terrain decoration"), "result": result, "count": n}
	poll_decoration()


func _place_job(rect: Rect2, result: Array, defs: Array[DecorationDef]) -> void:
	if defs.is_empty():
		return
	result.assign(Decorator.place(output, decoration_registry, rect, defs))


func _finish_decoration(t: TerrainTile, apply: bool = true) -> void:
	var job: Dictionary = _pending[t]
	WorkerThreadPool.wait_for_task_completion(job.task)
	_pending.erase(t)
	if not apply or not is_instance_valid(t):
		return
	var placed: Array[Decorator.Placed] = []
	placed.assign(job.result)
	for p: Decorator.Placed in placed:
		if not p.keep_y:
			p.transform.origin.y = height_at(p.transform.origin.x, p.transform.origin.z) + p.lift
	var d: DecoratorTile = DecoratorTile.new()
	d.name = "Decor_%s" % t.name
	d.ground = height_at
	d.build(placed, _prop_cache)
	add_child(d)
	_decorated[t] = d
	_decorated_count[t] = job.count


func _clear_decoration() -> void:
	for t: TerrainTile in _pending.keys():
		_finish_decoration(t, false)
	for t: TerrainTile in _decorated:
		(_decorated[t] as DecoratorTile).free()
	_decorated.clear()
	_decorated_count.clear()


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
	var t: TerrainTile = _detail_tile_at(x, z)
	if t != null and t.detail:
		return t.sampled_height(x, z)
	return output.height.sample(x, z)


## Height (world y) of the drawn ground at (x, z): on the mesh triangle under the point, where [method height_at] is
## the smooth height. Seat things that must touch the ground with this.
func mesh_height_at(x: float, z: float) -> float:
	var t: TerrainTile = _detail_tile_at(x, z)
	if t != null:
		return t.mesh_height(x, z)
	var g: TerrainGrid = output.height
	var fx: float = clampf((x - g.x_of(0)) / g.cell_m, 0.0, g.nx - 1.0)
	var fz: float = clampf((z - g.z_of(0)) / g.cell_m, 0.0, g.nz - 1.0)
	var i0: int = mini(int(floor(fx)), g.nx - 2)
	var j0: int = mini(int(floor(fz)), g.nz - 2)
	return TerrainTile.triangle_height(g.get_cell(i0, j0), g.get_cell(i0 + 1, j0), g.get_cell(i0, j0 + 1),
			g.get_cell(i0 + 1, j0 + 1), fx - i0, fz - j0)


## The surface at (x, z) as Vector2(rock weight 0..1, sediment thickness m): bilinear on the finished 2 m tile, else
## from the macro grids (rock from slope and sediment, as the detail pass derives it).
func surface_at(x: float, z: float) -> Vector2:
	var t: TerrainTile = _detail_tile_at(x, z)
	if t != null and t.detail:
		return t.sampled_surface(x, z)
	var g: TerrainGrid = output.height
	var fx: float = clampf((x - g.x_of(0)) / g.cell_m, 0.0, g.nx - 1.0)
	var fz: float = clampf((z - g.z_of(0)) / g.cell_m, 0.0, g.nz - 1.0)
	var i0: int = mini(int(floor(fx)), g.nx - 2)
	var j0: int = mini(int(floor(fz)), g.nz - 2)
	var u: float = fx - i0
	var v: float = fz - j0
	if _macro_rock.is_empty():
		_build_macro_rock()
	var k: int = j0 * g.nx + i0
	var r: float = lerpf(lerpf(_macro_rock[k], _macro_rock[k + 1], u), lerpf(_macro_rock[k + g.nx], _macro_rock[k + g.nx + 1], u), v)
	var sd: float = 0.0
	var sg: TerrainGrid = output.sediment
	if sg != null:
		sd = maxf(lerpf(lerpf(sg.data[k], sg.data[k + 1], u), lerpf(sg.data[k + g.nx], sg.data[k + g.nx + 1], u), v), 0.0)
	return Vector2(r, sd)


func _build_macro_rock() -> void:
	var g: TerrainGrid = output.height
	var d: DetailRules = TerrainRules.new().detail
	_macro_rock.resize(g.nx * g.nz)
	for j: int in range(g.nz):
		for i: int in range(g.nx):
			var im: int = maxi(i - 1, 0)
			var ip: int = mini(i + 1, g.nx - 1)
			var jm: int = maxi(j - 1, 0)
			var jp: int = mini(j + 1, g.nz - 1)
			var gx: float = (g.get_cell(ip, j) - g.get_cell(im, j)) / ((ip - im) * g.cell_m)
			var gz: float = (g.get_cell(i, jp) - g.get_cell(i, jm)) / ((jp - jm) * g.cell_m)
			var s: float = rad_to_deg(atan(sqrt(gx * gx + gz * gz)))
			var sed: float = 0.0
			if output.sediment != null:
				sed = maxf(output.sediment.data[j * g.nx + i], 0.0)
			_macro_rock[j * g.nx + i] = smoothstep(d.rock_slope_lo_deg, d.rock_slope_hi_deg, s) * (1.0 - smoothstep(1.0, 4.0, sed))


func _detail_tile_at(x: float, z: float) -> TerrainTile:
	if _preset == null or _detail_tiles.is_empty():
		return null
	var span: float = _preset.tile_cells * _preset.detail_cell_m
	var o: Vector2 = TerrainDetailTile.tile_origin(_preset, 0, 0)
	return _detail_tiles.get(Vector2i(floori((x - o.x) / span), floori((z - o.y) / span))) as TerrainTile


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


## Metres from (x, z) to the territory, 0 inside. Walks toward the apex seed in grid steps, which is inside by
## construction, so it is an upper bound that is exact to a cell.
func territory_distance(x: float, z: float) -> float:
	if in_territory(x, z):
		return 0.0
	var seed_pt: Vector3 = apex_seed_point()
	var from: Vector2 = Vector2(x, z)
	var to: Vector2 = Vector2(seed_pt.x, seed_pt.z)
	var total: float = from.distance_to(to)
	var step: float = output.height.cell_m
	var d: float = step
	while d < total:
		var p: Vector2 = from.move_toward(to, d)
		if in_territory(p.x, p.y):
			return d
		d += step
	return total


## The nearest point inside the territory on the way to the apex seed (x, z), for pulling a stray back in.
func pull_into_territory(x: float, z: float) -> Vector2:
	if in_territory(x, z):
		return Vector2(x, z)
	var seed_pt: Vector3 = apex_seed_point()
	var from: Vector2 = Vector2(x, z)
	var to: Vector2 = Vector2(seed_pt.x, seed_pt.z)
	return from.move_toward(to, territory_distance(x, z))


## Meshes and transforms for the holographic maps: the whole 10 m grid as one surface.
func map_meshes() -> Array:
	if output == null or output.height == null:
		return []
	if _map_mesh == null:
		var whole: TerrainTile = TerrainTile.new()
		whole.build(output.height, 0, 0, maxi(output.height.nx, output.height.nz), null)
		_map_mesh = whole.mesh
		whole.free()
	return [[_map_mesh, Transform3D.IDENTITY]]


## World (x, z) rectangle that bounds the territory mask.
func territory_bounds() -> Rect2:
	var g: TerrainGrid = output.height
	var lo: Vector2i = Vector2i(g.nx, g.nz)
	var hi: Vector2i = Vector2i(-1, -1)
	for j: int in range(g.nz):
		for i: int in range(g.nx):
			if output.territory[j * g.nx + i] != 0:
				lo = Vector2i(mini(lo.x, i), mini(lo.y, j))
				hi = Vector2i(maxi(hi.x, i), maxi(hi.y, j))
	if hi.x < 0:
		return Rect2()
	var a: Vector2 = g.cell_to_world(lo.x, lo.y)
	return Rect2(a, g.cell_to_world(hi.x, hi.y) - a)


## Each biome's ground tint colour by id, from its swatch in [param pal] (#2333). A swatch the palette lacks is left out,
## which the generator reads as neutral.
static func biome_tints(pal: Palette) -> Dictionary:
	var out: Dictionary = {}
	if pal == null:
		return out
	var swatches: Dictionary = BiomeGround.tint_swatches()
	for id: StringName in swatches:
		if pal.has(swatches[id]):
			out[id] = pal.color(swatches[id])
	return out
