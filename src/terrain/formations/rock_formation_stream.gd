class_name RockFormationStream
extends Node3D
## The rock formations of a dive site, built near the focus and freed out of range (M36.5, #2413). A child of the
## [TerrainSite], fed by its [method TerrainSite.update_focus], like the decoration.
##
## Each formation is cut into stretches of [constant STRETCH_M] along its guide. A stretch whose ground (its guide's
## points, pushed out to the foot and back by the block depth) comes within [member radius] of the focus is built on the
## worker pool: first, once per formation, the plan and the cells (on the ground as it was before the seabed cut,
## [method TerrainOutput.natural_height]), then the stretch's blocks and mesh ([RockMesh], seated on the cut ground).
## Finished stretches are added at most [member apply_per_frame] a frame; a stretch past [member radius] plus
## [member hysteresis_m] is freed, and a formation with no stretch left keeps its cells only while [member keep_cells]
## allows. Stretches within [member collision_range] of any focus point get a body (exterior layer, a concave shape
## of the mesh's triangles).
##
## Every stretch is built from the formation's seed alone, so it is the same whenever and wherever it is built, and on
## every peer. Nothing is synced.

## Metres of guide per stretch.
const STRETCH_M: float = 60.0
## How far out in front of the guide (past the foot) and back behind it a stretch's ground reaches, for distances.
const REACH_OUT_M: float = 30.0
const REACH_BACK_M: float = 50.0

## Stretches whose ground comes within this of the first focus point are built.
@export var radius: float = 350.0
## A built stretch is freed only past [member radius] plus this, so one at the edge does not flicker in and out.
@export var hysteresis_m: float = 60.0
## Stretches within this of a focus point have collision. 0 gives none.
@export var collision_range: float = 150.0
## Most finished stretches added to the scene in one frame (the rest wait for the next).
@export var apply_per_frame: int = 1
## Stretches given collision a frame, nearest first. A shape costs about 1.5 µs a triangle to build (a 60 m stretch is
## up to about 7k), so it is spread like the meshes.
@export var collision_per_frame: int = 1
## Formations whose cells are kept after their last stretch goes (most recently used first).
@export var keep_cells: int = 4

## The carve style (the rules' [method RockFormationRules.carve_style]); the blend preset if unset.
var style: RockCarveStyle = null
var output: TerrainOutput = null

## One stretch of a formation: its range along the guide and the ground it stands on.
class Stretch:
	extends RefCounted
	var formation: int = 0
	var index: int = 0
	var u0: float = 0.0
	var u1: float = 0.0
	## The world (x, z) rectangle its ground can reach.
	var rect: Rect2 = Rect2()
	var node: MeshInstance3D = null
	var body: StaticBody3D = null
	## The finished mesh's triangles, for its collision shape.
	var faces: PackedVector3Array = PackedVector3Array()


var _natural: TerrainGrid = null
var _material: RockFormationMaterial = null
var _stretches: Array[Stretch] = []
## formation index -> {task, cells: Array (RockCarve.Cells once done)}.
var _cells: Dictionary = {}
## Formation indices whose cells are done, most recently used last.
var _cells_used: Array[int] = []
## Stretch -> {task, result: Array [RockMesh.Arrays]} for stretches being built.
var _pending: Dictionary = {}
## Stretches whose build finished, waiting to be added.
var _ready: Array[Stretch] = []
var _built: Dictionary = {}


func _exit_tree() -> void:
	drain()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		drain()


## Lay out the stretches of [param out]'s formations. Nothing is built until [method update_focus].
func setup(out: TerrainOutput, carve_style: RockCarveStyle = null) -> void:
	clear()
	output = out
	style = carve_style
	if out == null or out.height == null:
		return
	for fi: int in out.formations.size():
		var fm: RockFormations.Formation = out.formations[fi]
		var n: int = fm.line.size()
		if n < 2:
			continue
		var length: float = fm.step_m * (n if fm.closed else n - 1)
		var count: int = maxi(1, ceili(length / STRETCH_M))
		for k: int in count:
			var s: Stretch = Stretch.new()
			s.formation = fi
			s.index = k
			# An open guide's end cells can lie a little past its ends: the first and last stretches take them.
			s.u0 = -INF if k == 0 and not fm.closed else length * k / count
			s.u1 = INF if k == count - 1 and not fm.closed else length * (k + 1) / count
			s.rect = _rect(fm, length * k / count, length * (k + 1) / count)
			_stretches.append(s)


## The stretches laid out by [method setup].
func stretches() -> Array[Stretch]:
	return _stretches


## Build what has come within range of [param focus_points] (the first one leads), free what has gone out of it, give
## the near ones collision, and add what has finished.
func update_focus(focus_points: Array[Vector3]) -> void:
	if output == null or focus_points.is_empty():
		return
	var f: Vector3 = focus_points[0]
	for s: Stretch in _stretches:
		var d: float = _distance(s.rect, f)
		var want: bool = d <= radius
		var keep: bool = d <= radius + hysteresis_m
		if want and not _built.has(s) and not _pending.has(s) and not _ready.has(s):
			_queue(s)
		elif not keep:
			_drop(s)
	poll()
	var wanting: Array[Stretch] = []
	var nearest: Dictionary = {}
	for s: Stretch in _built:
		var d: float = INF
		for p: Vector3 in focus_points:
			d = minf(d, _distance(s.rect, p))
		if collision_range > 0.0 and d <= collision_range:
			if s.body == null and s.node != null and not s.faces.is_empty():
				wanting.append(s)
				nearest[s] = d
		else:
			_disable_collision(s)
	wanting.sort_custom(func(a: Stretch, b: Stretch) -> bool: return nearest[a] < nearest[b])
	for k: int in mini(wanting.size(), maxi(collision_per_frame, 1)):
		_enable_collision(wanting[k])
	_release_cells()


## Start the jobs whose formation's cells are ready, and add up to [member apply_per_frame] finished stretches.
## Returns how many were added.
func poll() -> int:
	for fi: int in _cells.keys():
		var c: Dictionary = _cells[fi]
		if c.has("task") and WorkerThreadPool.is_task_completed(c.task as int):
			_complete_cells(fi)
	for s: Stretch in _pending.keys():
		var job: Dictionary = _pending[s]
		if not job.has("task"):
			if _cells_ready(s.formation):
				var result: Array = []
				job["result"] = result
				job["task"] = WorkerThreadPool.add_task(_stretch_job.bind(s, _cells[s.formation].cells, result), false,
						"rock formation stretch")
			continue
		if WorkerThreadPool.is_task_completed(job.task as int):
			_complete_stretch(s)
	var added: int = 0
	while not _ready.is_empty() and added < maxi(apply_per_frame, 1):
		var s: Stretch = _ready.pop_front()
		_apply(s)
		added += 1
	return added


## Block until everything queued is built and added (tests, and shots that must show the rock).
func finish() -> void:
	while not _pending.is_empty() or not _ready.is_empty() or _cells_busy():
		for fi: int in _cells.keys():
			if (_cells[fi] as Dictionary).has("task"):
				_complete_cells(fi)
		for s: Stretch in _pending.keys():
			if (_pending[s] as Dictionary).has("task"):
				_complete_stretch(s)
		var keep: int = apply_per_frame
		apply_per_frame = 1 << 20
		poll()
		apply_per_frame = keep


func _complete_cells(fi: int) -> void:
	var c: Dictionary = _cells[fi]
	WorkerThreadPool.wait_for_task_completion(c.task as int)
	c.erase("task")
	_touch_cells(fi)


func _complete_stretch(s: Stretch) -> void:
	var job: Dictionary = _pending[s]
	WorkerThreadPool.wait_for_task_completion(job.task as int)
	_pending.erase(s)
	var r: Array = job.result as Array
	s.set_meta(&"arrays", r[0] if not r.is_empty() else null)
	s.faces = r[1] if r.size() > 1 else PackedVector3Array()
	_ready.append(s)


## Wait out every worker job (nothing is added). The site's own exit and clear call it.
func drain() -> void:
	for fi: int in _cells.keys():
		if (_cells[fi] as Dictionary).has("task"):
			WorkerThreadPool.wait_for_task_completion(_cells[fi].task as int)
			(_cells[fi] as Dictionary).erase("task")
	for s: Stretch in _pending.keys():
		var job: Dictionary = _pending[s]
		if job.has("task"):
			WorkerThreadPool.wait_for_task_completion(job.task as int)
	_pending.clear()


## Free everything.
func clear() -> void:
	drain()
	for s: Stretch in _built.keys():
		_drop(s)
	_ready.clear()
	_built.clear()
	_cells.clear()
	_cells_used.clear()
	_stretches.clear()
	_natural = null
	output = null


func built_count() -> int:
	return _built.size()


func pending_count() -> int:
	return _pending.size() + _ready.size()


func collision_count() -> int:
	var n: int = 0
	for s: Stretch in _built:
		n += 1 if s.body != null else 0
	return n


## Formations whose cells are held.
func cells_count() -> int:
	return _cells.size()


## The built stretch's mesh node, or null.
func node_of(s: Stretch) -> MeshInstance3D:
	return s.node


func _queue(s: Stretch) -> void:
	if not _cells.has(s.formation):
		if _natural == null:
			_natural = output.natural_height()
		var holder: Array = []
		var fm: RockFormations.Formation = output.formations[s.formation]
		var st: RockCarveStyle = style if style != null else RockCarveStyle.preset(&"blend")
		_cells[s.formation] = {"cells": holder,
				"task": WorkerThreadPool.add_task(_cells_job.bind(fm, _natural, st, holder), false, "rock formation cells")}
	_pending[s] = {}
	poll()


func _cells_ready(fi: int) -> bool:
	return _cells.has(fi) and not (_cells[fi] as Dictionary).has("task") and not (_cells[fi].cells as Array).is_empty()


func _cells_busy() -> bool:
	for fi: int in _cells.keys():
		if (_cells[fi] as Dictionary).has("task"):
			return true
	return false


## On a worker: the formation's plan and cells, with the cell lookup grid made up front (stretch jobs share them and
## must only read).
static func _cells_job(fm: RockFormations.Formation, ground: TerrainGrid, st: RockCarveStyle, holder: Array) -> void:
	var plan: RockCarvePlan = RockCarvePlan.build(fm, ground, st)
	var cs: RockCarve.Cells = RockCarve.cells(plan)
	RockCarve.cell_at(cs, Vector2.ZERO)
	holder.append(cs)


## On a worker: one stretch's blocks and mesh arrays, about the stretch's own origin.
func _stretch_job(s: Stretch, holder: Array, result: Array) -> void:
	var cs: RockCarve.Cells = holder[0] as RockCarve.Cells
	var blocks: Array[RockCarve.Block] = RockCarve.blocks(cs, s.u0, s.u1)
	var g: TerrainGrid = output.height
	var ground: Callable = func(x: float, z: float) -> float: return g.sample(x, z)
	var origin: Vector3 = _origin(s)
	var a: RockMesh.Arrays = RockMesh.build(cs, blocks, ground, origin)
	var faces: PackedVector3Array = PackedVector3Array()
	faces.resize(a.index.size())
	for k: int in a.index.size():
		faces[k] = a.vertex[a.index[k]]
	result.append(a)
	result.append(faces)


func _origin(s: Stretch) -> Vector3:
	var c: Vector2 = s.rect.get_center()
	return Vector3(c.x, output.height.sample(c.x, c.y), c.y)


func _apply(s: Stretch) -> void:
	var a: RockMesh.Arrays = s.get_meta(&"arrays") as RockMesh.Arrays
	s.remove_meta(&"arrays")
	_built[s] = true
	if a == null or a.is_empty():
		s.faces = PackedVector3Array()
		return
	if _material == null:
		_material = RockFormationMaterial.for_role(&"floor_rock")
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Formation_%d_%d" % [s.formation, s.index]
	mi.mesh = a.to_mesh()
	mi.material_override = _material
	mi.position = _origin(s)
	add_child(mi)
	s.node = mi
	_touch_cells(s.formation)


func _drop(s: Stretch) -> void:
	if _pending.has(s):
		var job: Dictionary = _pending[s]
		if job.has("task"):
			WorkerThreadPool.wait_for_task_completion(job.task as int)
		_pending.erase(s)
	_ready.erase(s)
	if s.has_meta(&"arrays"):
		s.remove_meta(&"arrays")
	_disable_collision(s)
	if s.node != null:
		if is_inside_tree():
			s.node.queue_free()
		else:
			s.node.free()
		s.node = null
	s.faces = PackedVector3Array()
	_built.erase(s)


func _enable_collision(s: Stretch) -> void:
	if s.body != null or s.node == null or s.faces.is_empty():
		return
	var shape: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	shape.set_faces(s.faces)
	shape.backface_collision = true
	var cs: CollisionShape3D = CollisionShape3D.new()
	cs.shape = shape
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = TerrainTile.LAYER_EXTERIOR
	body.collision_mask = 0
	body.add_child(cs)
	s.node.add_child(body)
	s.body = body


func _disable_collision(s: Stretch) -> void:
	if s.body == null:
		return
	if is_instance_valid(s.body):
		s.body.get_parent().remove_child(s.body)
		s.body.free()
	s.body = null


func _touch_cells(fi: int) -> void:
	_cells_used.erase(fi)
	_cells_used.append(fi)


## Let go of the cells of formations with nothing built or building, beyond the [member keep_cells] used last.
func _release_cells() -> void:
	var busy: Dictionary = {}
	for s: Stretch in _built:
		busy[s.formation] = true
	for s: Stretch in _pending:
		busy[s.formation] = true
	for s: Stretch in _ready:
		busy[s.formation] = true
	var idle: Array[int] = []
	for fi: int in _cells_used:
		if not busy.has(fi) and not (_cells[fi] as Dictionary).has("task"):
			idle.append(fi)
	while idle.size() > keep_cells:
		var fi: int = idle.pop_front()
		_cells.erase(fi)
		_cells_used.erase(fi)


## The (x, z) rectangle the ground of the stretch [u0, u1] of `fm` can reach.
static func _rect(fm: RockFormations.Formation, u0: float, u1: float) -> Rect2:
	var n: int = fm.line.size()
	var i0: int = floori(u0 / fm.step_m)
	var i1: int = ceili(u1 / fm.step_m)
	var r: Rect2 = Rect2()
	var first: bool = true
	for i: int in range(i0, i1 + 1):
		var k: int = posmod(i, n) if fm.closed else clampi(i, 0, n - 1)
		var out: float = (fm.foot_v[k] if k < fm.foot_v.size() else 0.0) + REACH_OUT_M
		for p: Vector2 in [fm.line[k] + fm.normal[k] * out, fm.line[k] - fm.normal[k] * REACH_BACK_M]:
			if first:
				r = Rect2(p, Vector2.ZERO)
				first = false
			else:
				r = r.expand(p)
	return r


static func _distance(r: Rect2, p: Vector3) -> float:
	var dx: float = maxf(maxf(r.position.x - p.x, p.x - r.end.x), 0.0)
	var dz: float = maxf(maxf(r.position.y - p.z, p.z - r.end.y), 0.0)
	return sqrt(dx * dx + dz * dz)
