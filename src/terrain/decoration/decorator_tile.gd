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
			p.mesh = (n as MeshInstance3D).mesh
			p.local = here
			p.override = (n as MeshInstance3D).material_override
			parts.append(p)
	for c: Node in n.get_children():
		_collect(c, here, parts)


## Build the batches and body for [param placed]. Call once, on the main thread.
func build(placed: Array[Decorator.Placed], cache: Dictionary) -> void:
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
		sp.name = "Spawner_%s_%d" % [def.id, spawners.size()]
		sp.position = p.transform.origin
		sp.setup(sdef, PlacementSampler.hash_ints(int(p.transform.origin.x * 100.0), int(p.transform.origin.z * 100.0), String(def.id).hash(), 7))
		add_child(sp)
		spawners.append(sp)


func _add_batch(def: DecorationDef, part: PropMesh, list: Array[Decorator.Placed]) -> void:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = part.mesh
	mm.instance_count = list.size()
	for i: int in range(list.size()):
		mm.set_instance_transform(i, list[i].transform * part.local)
	var inst: MultiMeshInstance3D = MultiMeshInstance3D.new()
	inst.name = "Batch_%s_%d" % [def.id, batches.size()]
	inst.multimesh = mm
	inst.material_override = part.override
	add_child(inst)
	batches.append(inst)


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
		cs.transform = p.transform * Transform3D(Basis.IDENTITY, box.get_center())
		body.add_child(cs)
