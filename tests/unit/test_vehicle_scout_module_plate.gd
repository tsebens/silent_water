extends TestCase
## The generated scout module interface plate (M29.9, #2102): loads with no script, is a square frame matching the scout
## program, nothing lies behind the back face (X=0), and the opening is clear.

const SCENE: String = "res://assets/models/vehicles/scout_module_plate/scout_module_plate.tscn"
const SIZE: float = 1.0
const FRAME: float = 0.08


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D:
		out.append(n as MeshInstance3D)
	for c: Node in n.get_children():
		_meshes(c, out)


func _scripts(n: Node) -> int:
	var count: int = 1 if n.get_script() != null else 0
	for c: Node in n.get_children():
		count += _scripts(c)
	return count


func _bounds(root: Node3D) -> AABB:
	var meshes: Array[MeshInstance3D] = []
	_meshes(root, meshes)
	expect(meshes.size() > 0, "the plate has meshes")
	var total: AABB
	var first: bool = true
	for m: MeshInstance3D in meshes:
		var b: AABB = root.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
		total = b if first else total.merge(b)
		first = false
	return total


func test_loads_static_with_no_script() -> void:
	var n: Node3D = _make()
	expect(n != null, "scene loads")
	expect(_scripts(n) == 0, "static: no script on any node")
	n.queue_free()


func test_frame_is_square_and_centred() -> void:
	var n: Node3D = _make()
	var b: AABB = _bounds(n)
	expect(absf(b.size.y - SIZE) < 0.005 and absf(b.size.z - SIZE) < 0.005, "square %.2f m, got %s" % [SIZE, b.size])
	expect(absf(b.position.y + b.end.y) < 0.005 and absf(b.position.z + b.end.z) < 0.005, "centred on Y and Z: %s" % b)
	n.queue_free()


func test_nothing_behind_the_back_face() -> void:
	var n: Node3D = _make()
	var b: AABB = _bounds(n)
	expect(absf(b.position.x) < 0.001, "the back face is on X=0: %s" % b)
	expect(b.end.x > 0.05 and b.end.x < 0.1, "stands out 6 to 10 cm: %s" % b)
	var back: Marker3D = n.get_node_or_null("Back") as Marker3D
	expect(back != null and back.position.length() < 0.001, "Back anchor at the origin")
	n.queue_free()


func test_opening_is_clear() -> void:
	var n: Node3D = _make()
	var o: float = SIZE / 2.0 - FRAME
	var meshes: Array[MeshInstance3D] = []
	_meshes(n, meshes)
	var checked: int = 0
	for m: MeshInstance3D in meshes:
		var to_root: Transform3D = n.global_transform.affine_inverse() * m.global_transform
		for s: int in m.mesh.get_surface_count():
			var verts: PackedVector3Array = m.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v: Vector3 in verts:
				var p: Vector3 = to_root * v
				checked += 1
				expect(not (absf(p.y) < o - 0.001 and absf(p.z) < o - 0.001), "no vertex stands in the opening: %s" % p)
	expect(checked > 0, "vertices were checked")
	n.queue_free()
