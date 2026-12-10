class_name DecoratorTile
extends Node3D
## The scene side of terrain decoration for one tile: given the [Decorator.Placed] list for the tile, one
## [MultiMeshInstance3D] batch per prop mesh per entry, and one [StaticBody3D] holding a box per instance for the
## entries marked [member DecorationDef.collides]. Nothing here is replicated; every peer builds its own.

## One drawable part of a prop scene: a mesh and where it sits relative to the scene root.
class PropMesh:
	extends RefCounted
	var mesh: Mesh = null
	var local: Transform3D = Transform3D.IDENTITY
	var override: Material = null

## Collision body for the colliding entries, or null if there are none.
var body: StaticBody3D = null
## Draw batches, one per (entry, mesh).
var batches: Array[MultiMeshInstance3D] = []
## Spawner nodes, one per placed spawner entry.
var spawners: Array[Node3D] = []

## What each batch was built from, for [method reseat]: {inst, list, part}.
var _batch_src: Array[Dictionary] = []
## What each collision shape was built from: {node, placed, offset}.
var _shape_src: Array[Dictionary] = []
## Ground height (world y) at (x, z), handed to the ground creatures; invalid means they walk on the plane.
var ground: Callable = Callable()
## Spawner node -> its [Decorator.Placed].
var _spawner_src: Dictionary = {}


## The drawable parts of an entry's [param variant]th scene, cached in [param cache] (keyed by the scene) so a scene is read once.
static func parts_of(def: DecorationDef, cache: Dictionary, variant: int = 0) -> Array[PropMesh]:
	var scene: PackedScene = def.scene_at(variant)
	if scene == null:
		return [] as Array[PropMesh]
	if cache.has(scene):
		return cache[scene]
	var parts: Array[PropMesh] = []
	var root: Node = scene.instantiate()
	_collect(root, Transform3D.IDENTITY, parts)
	root.free()
	cache[scene] = parts
	return parts


## The first [ConvexPolygonShape3D] in the entry's [param variant]th scene, as {shape, local} (local to the scene root), or an
## empty dictionary if it has none. Cached in [param cache] beside the parts.
static func convex_of(def: DecorationDef, cache: Dictionary, variant: int = 0) -> Dictionary:
	var scene: PackedScene = def.scene_at(variant)
	if scene == null:
		return {}
	var key: String = "convex_%d" % scene.get_instance_id()
	if cache.has(key):
		return cache[key]
	var root: Node = scene.instantiate()
	var found: Dictionary = _find_convex(root, Transform3D.IDENTITY)
	root.free()
	cache[key] = found
	return found


static func _find_convex(n: Node, xf: Transform3D) -> Dictionary:
	var here: Transform3D = xf
	if n is Node3D:
		here = xf * (n as Node3D).transform
		if n is CollisionShape3D and (n as CollisionShape3D).shape is ConvexPolygonShape3D:
			return {"shape": (n as CollisionShape3D).shape, "local": here}
	for c: Node in n.get_children():
		var r: Dictionary = _find_convex(c, here)
		if not r.is_empty():
			return r
	return {}


static func _collect(n: Node, xf: Transform3D, parts: Array[PropMesh]) -> void:
	var here: Transform3D = xf
	if n is Node3D:
		here = xf * (n as Node3D).transform
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var p: PropMesh = PropMesh.new()
			p.mesh = RockMaterial.bind((n as MeshInstance3D).mesh)
			p.local = here
			p.override = (n as MeshInstance3D).material_override
			parts.append(p)
	for c: Node in n.get_children():
		_collect(c, here, parts)


## Build the batches and body for [param placed]. Call once, on the main thread.
func build(all_placed: Array[Decorator.Placed], cache: Dictionary) -> void:
	# A seat inside the sub's hull is skipped (#1795).
	var placed: Array[Decorator.Placed] = []
	for p: Decorator.Placed in all_placed:
		if not GroundCreatureGuard.inside(p.transform.origin):
			placed.append(p)
	var by_def: Dictionary = {}
	for p: Decorator.Placed in placed:
		if not by_def.has(p.def):
			by_def[p.def] = [] as Array[Decorator.Placed]
		(by_def[p.def] as Array[Decorator.Placed]).append(p)
	for def: DecorationDef in by_def:
		var list: Array[Decorator.Placed] = by_def[def]
		if def.kind == DecorationDef.Kind.SPAWNER:
			_add_spawners(def, list)
			continue
		var by_variant: Dictionary = {}
		for p: Decorator.Placed in list:
			if not by_variant.has(p.variant):
				by_variant[p.variant] = [] as Array[Decorator.Placed]
			(by_variant[p.variant] as Array[Decorator.Placed]).append(p)
		var variants: Array = by_variant.keys()
		variants.sort()
		for v: int in variants:
			var vlist: Array[Decorator.Placed] = by_variant[v]
			var parts: Array[PropMesh] = parts_of(def, cache, v)
			for part: PropMesh in parts:
				_add_batch(def, part, vlist)
			if def.collides:
				_add_bodies(parts, vlist, convex_of(def, cache, v))


## Spawner entries place a node each, not drawn props: the def's scene if it has one (its root has `setup(def, seed)`), else a [SchoolSpawner]. Each owns its creatures and is freed with this tile.
func _add_spawners(def: DecorationDef, list: Array[Decorator.Placed]) -> void:
	var sdef: SpawnerDef = def as SpawnerDef
	if sdef == null or DevSettings.no_creatures:
		return
	for p: Decorator.Placed in list:
		var sp: Node3D = (def.scene.instantiate() as Node3D) if def.scene != null else SchoolSpawner.new()
		if sp is HermitCrabSpawner:
			(sp as HermitCrabSpawner).ground = ground
		elif sp is IsopodSpawner:
			(sp as IsopodSpawner).ground = ground
		sp.name = "Spawner_%s_%d" % [def.id, spawners.size()]
		sp.position = p.transform.origin
		_spawner_src[sp] = p
		sp.setup(sdef, PlacementSampler.hash_ints(int(p.transform.origin.x * 100.0), int(p.transform.origin.z * 100.0), String(def.id).hash(), 7))
		add_child(sp)
		spawners.append(sp)


func _add_batch(def: DecorationDef, part: PropMesh, list: Array[Decorator.Placed]) -> void:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	# Per-instance data for the rock shader (#2299): r = silt, g = where the ground sits on the instance (model metres).
	mm.use_custom_data = true
	mm.mesh = part.mesh
	mm.instance_count = list.size()
	for i: int in range(list.size()):
		mm.set_instance_transform(i, list[i].transform * part.local)
		mm.set_instance_custom_data(i, custom_of(def, list[i]))
	var inst: MultiMeshInstance3D = MultiMeshInstance3D.new()
	inst.name = "Batch_%s_%d" % [def.id, batches.size()]
	inst.multimesh = mm
	inst.material_override = part.override
	add_child(inst)
	batches.append(inst)
	_batch_src.append({"inst": inst, "list": list, "part": part})


func _add_bodies(parts: Array[PropMesh], list: Array[Decorator.Placed], convex: Dictionary = {}) -> void:
	if parts.is_empty():
		return
	if body == null:
		body = StaticBody3D.new()
		body.name = "Body"
		add_child(body)
	if not convex.is_empty():
		for p: Decorator.Placed in list:
			var cc: CollisionShape3D = CollisionShape3D.new()
			cc.shape = convex.shape
			cc.transform = p.transform * (convex.local as Transform3D)
			body.add_child(cc)
			_shape_src.append({"node": cc, "placed": p, "offset": convex.local as Transform3D})
		return
	var box: AABB = AABB()
	for k: int in range(parts.size()):
		var a: AABB = parts[k].local * parts[k].mesh.get_aabb()
		box = a if k == 0 else box.merge(a)
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = box.size
	for p: Decorator.Placed in list:
		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.shape = shape
		var off: Transform3D = Transform3D(Basis.IDENTITY, box.get_center())
		cs.transform = p.transform * off
		body.add_child(cs)
		_shape_src.append({"node": cs, "placed": p, "offset": off})


## The per-instance custom data a batch draws [param p] with: r = silt, g = where the ground sits on it (model metres).
static func custom_of(def: DecorationDef, p: Decorator.Placed) -> Color:
	return Color(p.silt, def.burial_depth, 0.0, 0.0)


## The custom data each batch instance is drawn with ([method custom_of]), batch by batch, as [method batch_transforms].
func batch_customs(batch: int) -> Array[Color]:
	var out: Array[Color] = []
	var src: Dictionary = _batch_src[batch]
	for p: Decorator.Placed in src.list:
		out.append(custom_of(p.def, p))
	return out


## The transform each batch instance is drawn with, batch by batch (the headless renderer keeps no multimesh data to read back).
func batch_transforms(batch: int) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var src: Dictionary = _batch_src[batch]
	for p: Decorator.Placed in src.list:
		out.append(p.transform * (src.part as PropMesh).local)
	return out


## Re-seat every ground-snapped instance (not [member Decorator.Placed.keep_y]) on [param ground]: a Callable (x, z) -> ground y.
## Moves the draw batches, the collision shapes and the spawner nodes; spawner creatures keep their place relative to the spawner.
func reseat(ground: Callable) -> void:
	var moved: Dictionary = {}
	for src: Dictionary in _batch_src:
		for p: Decorator.Placed in src.list:
			_reseat_one(p, ground, moved)
	for src: Dictionary in _shape_src:
		_reseat_one(src.placed as Decorator.Placed, ground, moved)
	for sp: Node3D in _spawner_src:
		_reseat_one(_spawner_src[sp] as Decorator.Placed, ground, moved)
	for src: Dictionary in _batch_src:
		var mm: MultiMesh = (src.inst as MultiMeshInstance3D).multimesh
		var list: Array = src.list
		for i: int in range(list.size()):
			mm.set_instance_transform(i, (list[i] as Decorator.Placed).transform * (src.part as PropMesh).local)
	for src: Dictionary in _shape_src:
		(src.node as CollisionShape3D).transform = (src.placed as Decorator.Placed).transform * (src.offset as Transform3D)
	for sp: Node3D in _spawner_src:
		sp.position = (_spawner_src[sp] as Decorator.Placed).transform.origin


func _reseat_one(p: Decorator.Placed, ground: Callable, done: Dictionary) -> void:
	if p.keep_y or done.has(p):
		return
	done[p] = true
	p.transform.origin.y = float(ground.call(p.transform.origin.x, p.transform.origin.z)) + p.lift
