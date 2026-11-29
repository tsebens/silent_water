extends TestCase
## The generated dry maintenance cube (#1147): a static scene of local solids and anchors; the cube is
## 4 x 3 x 3 m with the diver's lock (1.5 m) on its +X side.

const SCENE: String = "res://assets/models/facilities/dry_cube/dry_cube.tscn"
const ANCHORS: Array[StringName] = [&"chamber", &"diver_lock", &"console", &"breakers", &"data_coil", &"locker"]


func _aabb_of(root: Node3D, node: Node3D) -> AABB:
	var out: AABB = AABB()
	var first: bool = true
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi: MeshInstance3D = n as MeshInstance3D
			var xf: Transform3D = root.global_transform.affine_inverse() * mi.global_transform
			var box: AABB = xf * mi.mesh.get_aabb()
			out = box if first else out.merge(box)
			first = false
		stack.append_array(n.get_children())
	return out


func _load() -> Node3D:
	var cube: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(cube)
	return cube


func test_anchors_exist_and_sit_inside_the_scene() -> void:
	var cube: Node3D = _load()
	var whole: AABB = _aabb_of(cube, cube).grow(0.01)
	for a: StringName in ANCHORS:
		var m: Node = cube.get_node_or_null(NodePath(String(a)))
		expect(m is Marker3D, "anchor %s is a Marker3D" % a)
		if m is Marker3D:
			expect(whole.has_point((m as Marker3D).position), "anchor %s is within the scene's bounds" % a)
	var lock: Marker3D = cube.get_node("diver_lock") as Marker3D
	var chamber: Marker3D = cube.get_node("chamber") as Marker3D
	expect(lock.position.x > chamber.position.x + 3.0, "the lock's outer door is toward +X of the chamber")
	cube.queue_free()


func test_cube_bounds_match_the_program() -> void:
	var cube: Node3D = _load()
	var ext: AABB = _aabb_of(cube, cube.get_node("Exterior") as Node3D)
	expect(absf(ext.position.y) < 0.05, "floor at Y=0 (%.3f)" % ext.position.y)
	expect(absf(ext.size.y - 3.0) < 0.1, "3 m high (%.3f)" % ext.size.y)
	expect(absf(ext.size.z - 3.0) < 0.1, "3 m deep (%.3f)" % ext.size.z)
	expect(absf(ext.position.z + 1.5) < 0.1, "centred on Z (%.3f)" % ext.position.z)
	expect(absf(ext.position.x + 2.0) < 0.1, "cube starts at X=-2 (%.3f)" % ext.position.x)
	expect(absf(ext.size.x - 5.5) < 0.1, "cube 4 m plus a 1.5 m lock on +X (%.3f)" % ext.size.x)
	var inside: AABB = _aabb_of(cube, cube.get_node("Interior") as Node3D)
	expect(ext.grow(0.0).encloses(inside), "the interior is inside the exterior")
	cube.queue_free()


func test_no_node_has_a_script() -> void:
	var cube: Node3D = _load()
	var stack: Array[Node] = [cube]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		expect(n.get_script() == null, "%s has no script" % n.name)
		stack.append_array(n.get_children())
	cube.queue_free()
