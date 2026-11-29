class_name TerrainTileScheduler
extends RefCounted
## Generates the 2 m detail tiles of a map on the [WorkerThreadPool], nearest the start first (#980).
##
## Tasks are queued in distance order and finished tiles are released on the main thread in that same order
## ([method poll] or [method wait_all]), so what the player sees fill in, and when [signal start_ready] fires, does
## not depend on thread timing. The tiles themselves are pure functions of their inputs ([TerrainDetailTile]), so
## the result is the same however the pool schedules them.

## A tile is finished and released. Emitted on the caller's thread, in [member order] order.
signal tile_finished(tx: int, tz: int, tile: TerrainDetailTile.Tile)
## Every tile within [member start_radius] of the start is finished. Emitted once, before the next tile's
## [signal tile_finished].
signal start_ready

## Tiles whose rectangle is within this many metres of the start count as the start area.
var start_radius: float = 200.0
## Tile coordinates (Vector2i) nearest the start first.
var order: Array[Vector2i] = []
## How many leading tiles of [member order] are the start area (at least one).
var start_count: int = 0

var _out: TerrainOutput = null
var _stations: StationList = null
var _preset: MapPreset = null
var _rules: TerrainRules = null
var _seed: int = 0
var _context: TerrainDetailTile.Context = null
var _tasks: Array[int] = []
var _results: Array = []
var _released: int = 0
var _start_fired: bool = false
var _started: bool = false


func _init(out: TerrainOutput, stations: StationList, preset: MapPreset, rules: TerrainRules, seed_value: int,
		p_start_radius: float = 200.0) -> void:
	_out = out
	_stations = stations
	_preset = preset
	_rules = rules
	_seed = seed_value
	start_radius = p_start_radius
	var counts: Vector2i = TerrainDetailTile.tile_counts(preset)
	var start: Vector2 = Vector2(out.start.x, out.start.y)
	var span: float = preset.tile_cells * preset.detail_cell_m
	var keyed: Array[Vector3] = []
	for tz: int in range(counts.y):
		for tx: int in range(counts.x):
			var o: Vector2 = TerrainDetailTile.tile_origin(preset, tx, tz)
			var dx: float = maxf(maxf(o.x - start.x, start.x - (o.x + span)), 0.0)
			var dz: float = maxf(maxf(o.y - start.y, start.y - (o.y + span)), 0.0)
			keyed.append(Vector3(sqrt(dx * dx + dz * dz), tx, tz))
	# Distance, then row-major, so ties are stable.
	keyed.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		if a.x != b.x:
			return a.x < b.x
		if a.z != b.z:
			return a.z < b.z
		return a.y < b.y)
	start_count = 0
	for k: Vector3 in keyed:
		order.append(Vector2i(int(k.y), int(k.z)))
		if k.x <= start_radius:
			start_count += 1
	start_count = maxi(start_count, 1) if not order.is_empty() else 0
	_results.resize(order.size())


func tile_total() -> int:
	return order.size()


func finished_count() -> int:
	return _released


func is_done() -> bool:
	return _started and _released >= order.size()


func is_start_ready() -> bool:
	return _start_fired


## Prepare the shared macro fields (on this thread) and queue every tile.
func begin() -> void:
	if _started:
		return
	_started = true
	_context = TerrainDetailTile.prepare(_out, _stations, _preset, _rules)
	for k: int in range(order.size()):
		_tasks.append(WorkerThreadPool.add_task(_run.bind(k), false, "terrain detail tile"))
	if order.is_empty():
		_start_fired = true


func _run(k: int) -> void:
	var t: Vector2i = order[k]
	_results[k] = TerrainDetailTile.build(_out, _stations, _preset, _rules, t.x, t.y, _seed, _context)


## Release the tiles finished so far, in order. Returns how many were released.
func poll() -> int:
	var n: int = 0
	while _released < order.size() and WorkerThreadPool.is_task_completed(_tasks[_released]):
		_release()
		n += 1
	return n


## Block until every tile is finished and released.
func wait_all() -> void:
	while _released < order.size():
		_release()


## Wait out the running tasks without releasing them (before the owner goes away).
func drain() -> void:
	for k: int in range(_released, _tasks.size()):
		WorkerThreadPool.wait_for_task_completion(_tasks[k])
	_released = order.size()
	_tasks.clear()


func _release() -> void:
	var k: int = _released
	WorkerThreadPool.wait_for_task_completion(_tasks[k])
	_released += 1
	var t: Vector2i = order[k]
	var tile: TerrainDetailTile.Tile = _results[k]
	_results[k] = null
	tile_finished.emit(t.x, t.y, tile)
	if not _start_fired and _released >= start_count:
		_start_fired = true
		start_ready.emit()
