extends TestCase
## The expedition ship's deck grey box (M38.1, #2476): the scene loads, its anchors exist, the moon pool's size is one
## program parameter and the scene follows it, the iris closes the pool, and the skylights stay off the gantry.

const SCENE: String = "res://assets/models/vehicles/expedition_deck_grey_box/expedition_deck_grey_box.tscn"
const PROGRAM: String = "res://assets/models/vehicles/expedition_deck_grey_box/program.yaml"
const ANCHORS: Array[String] = ["pool", "iris", "gantry_rail_start", "gantry_rail_end", "arm_mount",
		"arm_target_workhorse_0", "arm_target_workhorse_1", "arm_target_scout_0", "arm_target_scout_1"]


func _program_text() -> String:
	return FileAccess.get_file_as_string(PROGRAM)


## The pool size, read from the program's one `moon_pool_size_m` line.
func _pool_size() -> Vector2:
	var found: Vector2 = Vector2.ZERO
	for line: String in _program_text().split("\n"):
		var s: String = line.strip_edges()
		if s.begins_with("moon_pool_size_m:"):
			var body: String = s.get_slice("#", 0).get_slice("[", 1).get_slice("]", 0)
			var parts: PackedStringArray = body.split(",")
			found = Vector2(parts[0].strip_edges().to_float(), parts[1].strip_edges().to_float())
	return found


func _to_root(n: Node3D, root: Node3D) -> Transform3D:
	var xf: Transform3D = Transform3D.IDENTITY
	var cur: Node = n
	while cur != root and cur is Node3D:
		xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _faces(root: Node3D, node_name: String) -> PackedVector3Array:
	var faces: PackedVector3Array = PackedVector3Array()
	var holder: Node = root.get_node(node_name)
	var stack: Array[Node] = [holder]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi: MeshInstance3D = n as MeshInstance3D
			var xf: Transform3D = _to_root(mi, root)
			for v: Vector3 in mi.mesh.get_faces():
				faces.append(xf * v)
		stack.append_array(n.get_children())
	return faces


func _mesh(root: Node3D, node_name: String) -> TriangleMesh:
	var tm: TriangleMesh = TriangleMesh.new()
	tm.create_from_faces(_faces(root, node_name))
	return tm


func _load() -> Node3D:
	var packed: PackedScene = load(SCENE) as PackedScene
	expect(packed != null, "the scene loads")
	var root: Node3D = packed.instantiate() as Node3D
	return root


func test_the_scene_loads_with_its_anchors() -> void:
	var root: Node3D = _load()
	for a: String in ANCHORS:
		expect(root.get_node_or_null(a) is Marker3D, "anchor %s exists" % a)
	root.queue_free()


func test_the_pool_size_is_one_program_parameter() -> void:
	expect(_program_text().count("moon_pool_size_m:") == 1, "the program names the pool's size once")
	var size: Vector2 = _pool_size()
	expect(size.x > 10.0 and size.y > 12.0, "the pool is the heavy's size or larger (%s)" % str(size))
	var root: Node3D = _load()
	var faces: PackedVector3Array = _faces(root, "Fittings")
	# the iris leaves are the fittings mesh's lowest-reaching flat top at the deck: find its x and z extent at y 0
	var lo: Vector2 = Vector2(INF, INF)
	var hi: Vector2 = Vector2(-INF, -INF)
	for v: Vector3 in faces:
		if absf(v.y) < 0.001:
			lo = Vector2(minf(lo.x, v.x), minf(lo.y, v.z))
			hi = Vector2(maxf(hi.x, v.x), maxf(hi.y, v.z))
	expect(absf((hi.x - lo.x) - size.x) < 0.15, "the iris is the pool's width (%f)" % (hi.x - lo.x))
	expect(absf((hi.y - lo.y) - size.y) < 0.15, "the iris is the pool's length (%f)" % (hi.y - lo.y))
	var pool: Vector3 = (root.get_node("pool") as Node3D).position
	expect(absf(pool.x - (lo.x + hi.x) / 2.0) < 0.01 and absf(pool.z - (lo.y + hi.y) / 2.0) < 0.01, "the pool anchor is at the iris's centre")
	root.queue_free()


func test_the_iris_closes_the_pool_and_the_hall_floor_is_solid_elsewhere() -> void:
	var root: Node3D = _load()
	var pool: Vector3 = (root.get_node("pool") as Node3D).position
	var hit_fit: Dictionary = _mesh(root, "Fittings").intersect_ray(pool + Vector3(1.3, 3, 0.4), Vector3.DOWN)
	expect(not hit_fit.is_empty() and absf((hit_fit["position"] as Vector3).y) < 0.01, "a ray down the pool meets the iris at deck level")
	var hall: TriangleMesh = _mesh(root, "Hall")
	var open: Dictionary = hall.intersect_ray(pool + Vector3(0, 3, 0), Vector3.DOWN)
	expect(open.is_empty(), "the pool is open through the floor: the iris is what closes it")
	var beside: Dictionary = hall.intersect_ray(Vector3(9.0, 3.0, 10.0), Vector3.DOWN)
	expect(not beside.is_empty() and absf((beside["position"] as Vector3).y) < 0.01, "the deck is solid at its level beside the pool")
	root.queue_free()


func test_the_skylights_are_open_and_the_roof_over_the_gantry_is_not() -> void:
	var root: Node3D = _load()
	var hall: TriangleMesh = _mesh(root, "Hall")
	var rail_z: float = (root.get_node("gantry_rail_start") as Node3D).position.z + 5.0
	var up: Dictionary = hall.intersect_ray(Vector3(0.0, 8.0, rail_z), Vector3.UP)
	expect(not up.is_empty(), "the roof is closed over the gantry")
	var open_count: int = 0
	for x: float in [-5.0, 5.0]:
		for z: float in [-12.5, -2.5, 7.5]:
			if hall.intersect_ray(Vector3(x, 8.0, z), Vector3.UP).is_empty():
				open_count += 1
	expect(open_count == 6, "the skylights are open either side of the gantry (%d of 6)" % open_count)
	root.queue_free()
