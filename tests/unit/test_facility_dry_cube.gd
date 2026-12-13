extends TestCase
## The generated access cube (#1147, #2403): a baked concrete shell, 4 x 3 x 3 m with the diver's lock (1.5 m) on its
## +X side, carrying the shared docking collar on its roof and the capsule wall hatch on the lock.

const SCENE: String = "res://assets/models/facilities/dry_cube/dry_cube.tscn"
const ANCHORS: Array[StringName] = [&"chamber", &"diver_lock", &"console", &"breakers", &"data_coil", &"locker", &"dock_saddle", &"roof_hatch", &"connector"]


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
	var whole: AABB = _aabb_of(cube, cube).grow(0.05)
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
	expect(absf(ext.size.y - 3.0) < 0.1, "3 m cube (%.3f)" % ext.size.y)
	expect(absf(ext.size.z - 3.0) < 0.1, "3 m deep (%.3f)" % ext.size.z)
	expect(absf(ext.position.z + 1.5) < 0.1, "centred on Z (%.3f)" % ext.position.z)
	expect(absf(ext.position.x + 2.0) < 0.1, "cube starts at X=-2 (%.3f)" % ext.position.x)
	expect(absf(ext.size.x - 5.5) < 0.1, "cube 4 m plus a 1.5 m lock on +X (%.3f)" % ext.size.x)
	cube.queue_free()


func test_only_the_shell_and_the_hatch_have_scripts() -> void:
	# The shell maps its materials (SurfaceMaterialMap) and the lock's hatch is the shared HingedHatch; nothing else
	# in the cube has behaviour.
	var cube: Node3D = _load()
	var hatch: Node = cube.get_node("LockHatch")
	expect(hatch is HingedHatch, "the lock's hatch is the shared capsule wall hatch")
	var stack: Array[Node] = [cube]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == hatch:
			continue
		expect(n.get_script() == null or n is SurfaceMaterialMap, "%s has no script" % n.name)
		stack.append_array(n.get_children())
	cube.queue_free()


func test_collar_faces_up_and_the_hatch_faces_out_of_the_lock() -> void:
	var cube: Node3D = _load()
	var collar: Node3D = cube.get_node("DockingCollar") as Node3D
	var hatch: Node3D = cube.get_node("LockHatch") as Node3D
	expect(collar.transform.basis.z.is_equal_approx(Vector3.UP), "the collar's mating face is up")
	expect(hatch.transform.basis.z.normalized().is_equal_approx(Vector3.RIGHT), "the hatch's operator side is +X, outside the lock")
	# The shared hatch opens 0.6 x 1.2 m; the cube scales it so a suited diver fits (1.0 x 2.0 m).
	var scale: Vector3 = hatch.transform.basis.get_scale()
	expect(is_equal_approx(scale.x, scale.y) and is_equal_approx(scale.y, scale.z), "the hatch is scaled evenly (%s)" % scale)
	expect(0.6 * scale.x >= 0.999 and 1.2 * scale.y >= 1.999, "the hatch's clear opening takes a suited diver (%.2f x %.2f m)" % [0.6 * scale.x, 1.2 * scale.y])
	expect(absf(collar.position.y - 3.0) < 0.02, "the collar stands on the roof (%.3f)" % collar.position.y)
	expect(absf(hatch.position.x - 3.5) < 0.02, "the hatch is on the lock's outer wall (%.3f)" % hatch.position.x)
	var seal: Marker3D = collar.get_node("Seal") as Marker3D
	var saddle: Marker3D = cube.get_node("dock_saddle") as Marker3D
	expect((cube.global_transform.affine_inverse() * seal.global_position).distance_to(saddle.position) < 0.01,
		"the dock_saddle anchor is the collar's seal face")
	cube.queue_free()


func test_access_cube_roof_anchors_match_the_program() -> void:
	# program: plinth 0.5 m, saddle top 3.85 m on the plinth, i.e. 3.35 m in this scene; the collar's seal face is there
	var cube: Node3D = _load()
	var saddle: Vector3 = (cube.get_node("dock_saddle") as Marker3D).position
	var hatch: Vector3 = (cube.get_node("roof_hatch") as Marker3D).position
	var conn: Vector3 = (cube.get_node("connector") as Marker3D).position
	expect(absf(saddle.y + 0.5 - 3.85) < 0.05, "the seal face is 3.85 m up on the plinth (%.3f)" % (saddle.y + 0.5))
	expect(absf(saddle.x) < 0.1 and absf(saddle.z) < 0.1, "the dock is on the cube's centre")
	expect(Vector2(hatch.x, hatch.z).distance_to(Vector2(saddle.x, saddle.z)) < 0.1, "the shaft's mouth is under the dock")
	expect(Vector2(conn.x, conn.z).distance_to(Vector2(saddle.x, saddle.z)) < 0.1, "connector is at the dock's centre")
	cube.queue_free()
