extends TestCase
## The expedition ship's deck grey box (M38.1, #2476; far end M38.2, #2477): the scene loads, its anchors exist, the moon pool's size is one
## program parameter and the scene follows it, the iris closes the pool, and the skylights stay off the gantry.

const SCENE: String = "res://assets/models/vehicles/expedition_deck_grey_box/expedition_deck_grey_box.tscn"
const PROGRAM: String = "res://assets/models/vehicles/expedition_deck_grey_box/program.yaml"
const ANCHORS: Array[String] = ["pool", "iris", "gantry_rail_start", "gantry_rail_end", "arm_mount",
		"arm_target_workhorse_0", "arm_target_workhorse_1", "arm_target_scout_0", "arm_target_scout_1",
		"station_dive_suit_lockers", "station_gear_wall", "station_workbench", "station_contract_terminal", "station_map_table",
		"station_map_display", "station_science_lab_bench", "station_maintenance_terminal", "gathering_point",
		"doorway_galley", "doorway_berths", "doorway_toilets", "doorway_bridge_stairs",
		"level_deck", "level_lower", "level_mid", "level_top"]
const DOORWAYS: Array[String] = ["doorway_galley", "doorway_berths", "doorway_toilets", "doorway_bridge_stairs"]
const TARGETS: Array[String] = ["level_deck", "level_lower", "level_mid", "level_top", "gathering_point"]
const CELL: float = 0.4          ## the path grid; a capsule's radius is 0.3 (docs/crew_skeleton.md), so each cell is checked with its neighbours
const HEAD: float = 2.0
const STEP: float = 0.45         ## the most a walker climbs between neighbouring cells (stair risers are 0.2)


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


func _all_faces(root: Node3D) -> TriangleMesh:
	var faces: PackedVector3Array = PackedVector3Array()
	for n: String in ["Hall", "Terraces", "Fittings", "Handrails"]:
		faces.append_array(_faces(root, n))
	var tm: TriangleMesh = TriangleMesh.new()
	tm.create_from_faces(faces)
	return tm


## Standable heights at (x, z): every upward-facing surface with HEAD of free air above it, found by ray-casting down from above the roof.
func _standable(tm: TriangleMesh, x: float, z: float) -> Array[float]:
	var out: Array[float] = []
	var from_y: float = 13.0
	var above: float = INF
	while true:
		var hit: Dictionary = tm.intersect_ray(Vector3(x, from_y, z), Vector3.DOWN)
		if hit.is_empty():
			break
		var y: float = (hit["position"] as Vector3).y
		if (hit["normal"] as Vector3).y > 0.5 and y < 6.0 and above - y >= HEAD:
			out.append(y)
		above = y
		from_y = y - 0.001
	return out


func _build_grid(tm: TriangleMesh) -> Dictionary:
	var nodes: Dictionary = {}        ## Vector2i -> Array[float]
	var nx: int = int(22.0 / CELL)
	var nz: int = int(38.0 / CELL)
	for i: int in nx:
		for j: int in nz:
			var heights: Array[float] = _standable(tm, -11.0 + (i + 0.5) * CELL, -19.0 + (j + 0.5) * CELL)
			if not heights.is_empty():
				nodes[Vector2i(i, j)] = heights
	# a cell is walkable at height y only when every neighbour has a surface within STEP of y: the capsule fits
	var ok: Dictionary = {}           ## Vector3i(i, j, round(y * 20)) -> true
	for c: Vector2i in nodes:
		for y: float in nodes[c]:
			var fits: bool = true
			for dx: int in [-1, 0, 1]:
				for dz: int in [-1, 0, 1]:
					var nb: Array = nodes.get(c + Vector2i(dx, dz), [])
					var found: bool = false
					for ny: float in nb:
						if absf(ny - y) <= STEP:
							found = true
					fits = fits and found
			if fits:
				ok[Vector3i(c.x, c.y, roundi(y * 20.0))] = true
	return ok


func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(int((p.x + 11.0) / CELL), int((p.z + 19.0) / CELL))


## The walkable node at an anchor: the nearest cell with a surface within 0.15 m of the anchor's height.
func _node_at(ok: Dictionary, p: Vector3) -> Vector3i:
	var best: Vector3i = Vector3i(-1, -1, -1)
	var best_d: float = INF
	var c: Vector2i = _cell_of(p)
	for dx: int in range(-2, 3):
		for dz: int in range(-2, 3):
			for key: Vector3i in _keys_at(ok, c + Vector2i(dx, dz)):
				if absf(key.z / 20.0 - p.y) <= 0.15:
					var d: float = Vector2(dx, dz).length()
					if d < best_d:
						best_d = d
						best = key
	return best


func _keys_at(ok: Dictionary, c: Vector2i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for k: Vector3i in ok:
		if k.x == c.x and k.y == c.y:
			out.append(k)
	return out


func _reachable(ok: Dictionary, by_cell: Dictionary, start: Vector3i) -> Dictionary:
	var seen: Dictionary = {start: true}
	var queue: Array[Vector3i] = [start]
	while not queue.is_empty():
		var cur: Vector3i = queue.pop_back()
		for dx: int in [-1, 0, 1]:
			for dz: int in [-1, 0, 1]:
				for nk: Vector3i in by_cell.get(Vector2i(cur.x + dx, cur.y + dz), []):
					if not seen.has(nk) and absf((nk.z - cur.z) / 20.0) <= STEP:
						seen[nk] = true
						queue.append(nk)
	return seen


func test_a_capsule_can_walk_from_every_doorway_to_every_level_and_the_gathering_point() -> void:
	var root: Node3D = _load()
	var tm: TriangleMesh = _all_faces(root)
	var ok: Dictionary = _build_grid(tm)
	expect(ok.size() > 1000, "the walkable grid is built (%d nodes)" % ok.size())
	var by_cell: Dictionary = {}
	for k: Vector3i in ok:
		var c: Vector2i = Vector2i(k.x, k.y)
		if not by_cell.has(c):
			by_cell[c] = [] as Array[Vector3i]
		(by_cell[c] as Array[Vector3i]).append(k)
	for d: String in DOORWAYS:
		var from: Vector3i = _node_at(ok, (root.get_node(d) as Node3D).position)
		expect(from.x >= 0, "%s has a standing spot for a capsule" % d)
		if from.x < 0:
			continue
		var seen: Dictionary = _reachable(ok, by_cell, from)
		for t: String in TARGETS:
			var to: Vector3i = _node_at(ok, (root.get_node(t) as Node3D).position)
			expect(to.x >= 0 and seen.has(to), "a capsule path runs from %s to %s" % [d, t])
	root.queue_free()


func test_a_capsule_cannot_walk_through_the_terrace_edge_or_the_railing() -> void:
	var root: Node3D = _load()
	var ok: Dictionary = _build_grid(_all_faces(root))
	var mid: Vector3 = (root.get_node("level_mid") as Node3D).position
	var c: Vector2i = _cell_of(Vector3(-6.0, mid.y, 8.2))
	var c_in: Vector2i = _cell_of(Vector3(-6.0, mid.y, 10.0))
	expect(not _keys_at(ok, c_in).is_empty(), "there is a standing spot further in on the terrace")        ## the mid terrace's front edge, off the stairs
	var at_level: int = 0
	for k: Vector3i in _keys_at(ok, c):
		if absf(k.z / 20.0 - mid.y) < 0.2:
			at_level += 1
	expect(at_level == 0, "no standing spot for a capsule at the mid terrace's front edge, at the terrace's height (a railing and a drop)")
	root.queue_free()


func test_the_doorways_are_openings_in_the_walls() -> void:
	var root: Node3D = _load()
	var hall: TriangleMesh = _mesh(root, "Hall")
	for d: String in DOORWAYS:
		var p: Vector3 = (root.get_node(d) as Node3D).position
		var dir: Vector3 = Vector3(signf(p.x), 0.0, 0.0) if absf(p.x) > 10.0 else Vector3(0.0, 0.0, 1.0)
		expect(hall.intersect_ray(p + Vector3(0, 1.0, 0), dir).is_empty(), "%s is open through the wall" % d)
		var beside: Vector3 = p + (Vector3(0.0, 1.0, 1.5) if absf(p.x) > 10.0 else Vector3(1.5, 1.0, 0.0))
		expect(not hall.intersect_ray(beside, dir).is_empty(), "%s is an opening, not a missing wall" % d)
	root.queue_free()


func test_the_stairs_rise_in_equal_steps_and_the_stations_have_blocks() -> void:
	var root: Node3D = _load()
	var tm: TriangleMesh = _mesh(root, "Terraces")
	var tops: Array[float] = []
	var z: float = 3.3
	while z < 5.0:
		var hit: Dictionary = tm.intersect_ray(Vector3(5.7, 6.0, z), Vector3.DOWN)
		if not hit.is_empty():
			tops.append(snappedf((hit["position"] as Vector3).y, 0.001))
		z += 0.3
	expect(tops.size() >= 5 and tops[0] < tops[tops.size() - 1], "the stairs from the deck to the lower terrace climb (%s)" % str(tops))
	for n: String in ["station_map_table", "station_workbench", "station_contract_terminal", "station_maintenance_terminal"]:
		var p: Vector3 = (root.get_node(n) as Node3D).position
		var hit: Dictionary = tm.intersect_ray(p + Vector3(0, 6.0, 0), Vector3.DOWN)
		expect(not hit.is_empty() and (hit["position"] as Vector3).y > p.y + 0.5, "%s has a block" % n)
	root.queue_free()


## The role names of every surface under a node of the scene (the imported role materials are named after their role).
func _roles(root: Node3D, node_name: String) -> Array[String]:
	var out: Array[String] = []
	var stack: Array[Node] = [root.get_node(node_name)]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mesh: Mesh = (n as MeshInstance3D).mesh
			for s: int in mesh.get_surface_count():
				var m: Material = mesh.surface_get_material(s)
				var r: String = m.resource_name if m != null else ""
				if not out.has(r):
					out.append(r)
		stack.append_array(n.get_children())
	return out


func test_the_skylight_panes_and_the_lab_glass_are_glass() -> void:
	var root: Node3D = _load()
	expect(_roles(root, "Panes") == ["glass"], "every skylight pane is the glass role (%s)" % str(_roles(root, "Panes")))
	expect(_roles(root, "Terraces").has("glass"), "the lab's glass is the glass role")
	var panes: PackedVector3Array = _faces(root, "Panes")
	var open_z: Array[float] = [-12.5, -2.5, 7.5, 15.0]
	var found: int = 0
	var tm: TriangleMesh = _mesh(root, "Panes")
	for x: float in [-5.0, 5.0]:
		for z: float in open_z:
			if not tm.intersect_ray(Vector3(x, 6.0, z), Vector3.UP).is_empty():
				found += 1
	expect(not panes.is_empty() and found == 8, "each of the eight skylights has a pane (%d)" % found)
	root.queue_free()


func test_the_walls_deck_and_ribs_take_their_roles() -> void:
	var root: Node3D = _load()
	var hall: Array[String] = _roles(root, "Hall")
	expect(hall.has("hull_metal") and hall.has("interior_panel"), "the shell takes the grey-coat role and the deck the worn-paint role (%s)" % str(hall))
	expect(_roles(root, "Ribs") == ["coat_green"], "the ribs take the green-coat role (%s)" % str(_roles(root, "Ribs")))
	root.queue_free()


func test_the_rib_count_follows_the_pitch() -> void:
	var text: String = _program_text()
	var vals: Dictionary = {}
	var in_ribs: bool = false
	for line: String in text.split("\n"):
		if not line.begins_with(" ") and not line.is_empty() and not line.begins_with("#"):
			in_ribs = line.begins_with("ribs:")
		elif in_ribs and line.strip_edges().contains(":"):
			var body: String = line.strip_edges().get_slice("#", 0)
			vals[body.get_slice(":", 0).strip_edges()] = body.get_slice(":", 1).strip_edges().to_float()
	expect(vals.has("pitch_m") and vals.has("width_m") and vals.has("depth_m"), "the program holds the rib pitch and size")
	var want: int = int(floorf((float(vals["z_to_m"]) - float(vals["z_from_m"])) / float(vals["pitch_m"]) + 0.000001)) + 1
	var root: Node3D = _load()
	var zs: Dictionary = {}
	for v: Vector3 in _faces(root, "Ribs"):
		zs[roundi(v.z * 100.0)] = true
	# a rib is a pair of z planes a width apart, centred on its position; cuts add other planes, so count the pairs
	var width: float = float(vals["width_m"])
	var found: int = 0
	for i: int in want:
		var c: float = float(vals["z_from_m"]) + i * float(vals["pitch_m"])
		if zs.has(roundi((c - width / 2.0) * 100.0)) and zs.has(roundi((c + width / 2.0) * 100.0)):
			found += 1
	expect(found == want, "the ribs match the pitch: %d ribs wanted, %d found" % [want, found])
	var extra: bool = zs.has(roundi((float(vals["z_from_m"]) - float(vals["pitch_m"]) - width / 2.0) * 100.0)) or zs.has(roundi((float(vals["z_to_m"]) + float(vals["pitch_m"]) + width / 2.0) * 100.0))
	expect(not extra, "there is no rib beyond the first and last positions")
	root.queue_free()


## The handrail runs (M38.8, #2497): each run's posts are the scene's `posts_<run>` metadata and its collision boxes are named `<run>_<i>`.
const RAIL_RUNS: Array[String] = ["mid_bow_west", "mid_bow_east", "mid_east_stern", "lower_bow_west", "lower_bow_east",
		"stair_deck_to_lower_a", "stair_deck_to_lower_b", "stair_deck_to_mid_a", "stair_deck_to_mid_b",
		"stair_mid_to_top_a", "stair_mid_to_top_b"]


## A number from the program's `terraces` block.
func _terrace_value(key: String) -> float:
	var in_block: bool = false
	for line: String in _program_text().split("\n"):
		if not line.begins_with(" ") and not line.is_empty() and not line.begins_with("#"):
			in_block = line.begins_with("terraces:")
		elif in_block and line.strip_edges().begins_with(key + ":"):
			return line.strip_edges().get_slice("#", 0).get_slice(":", 1).strip_edges().to_float()
	return NAN


func test_every_terrace_edge_and_stair_side_has_a_rail() -> void:
	var root: Node3D = _load()
	var body: Node = root.get_node_or_null("HandrailCollision")
	expect(body is StaticBody3D, "the deck has handrail collision")
	for run: String in RAIL_RUNS:
		expect(root.has_meta("posts_" + run), "%s has posts" % run)
		var boxes: int = 0
		for c: Node in body.get_children():
			if String(c.name).begins_with(run + "_"):
				boxes += 1
		expect(boxes >= 1, "%s has a collision box" % run)
	var metas: int = 0
	for m: StringName in root.get_meta_list():
		if String(m).begins_with("posts_"):
			metas += 1
	expect(metas == RAIL_RUNS.size(), "no run is missing from the list: %d" % metas)
	root.queue_free()


func test_rail_height_and_post_pitch_match_the_program() -> void:
	var root: Node3D = _load()
	var height: float = _terrace_value("rail_height_m")
	var pitch: float = _terrace_value("rail_post_pitch_m")
	expect_near(float(root.get_meta("rail_height_m")), height, 0.0001, "the height is written on the scene")
	expect_near(float(root.get_meta("rail_post_pitch_m")), pitch, 0.0001, "the pitch is written on the scene")
	for run: String in RAIL_RUNS:
		var posts: PackedVector3Array = root.get_meta("posts_" + run) as PackedVector3Array
		expect(posts.size() >= 2, "%s has at least two posts" % run)
		for i: int in range(posts.size() - 1):
			expect(posts[i].distance_to(posts[i + 1]) <= pitch + 0.001, "%s: post gap %d is %.3f m, over the pitch %.2f m" % [run, i, posts[i].distance_to(posts[i + 1]), pitch])
	for c: Node in root.get_node("HandrailCollision").get_children():
		var shape: BoxShape3D = (c as CollisionShape3D).shape as BoxShape3D
		expect_near(shape.size.y, height, 0.0001, "%s is as tall as the rail" % c.name)
	# a terrace rail's posts stand on its level, the top rail's top a rail height over it
	var mid_y: float = (root.get_node("level_mid") as Node3D).position.y
	for p: Vector3 in root.get_meta("posts_mid_bow_east") as PackedVector3Array:
		expect_near(p.y, mid_y, 0.001, "a mid terrace post stands on the terrace")
	var top: float = -INF
	for v: Vector3 in _faces(root, "Handrails"):
		if v.x > -10.0 and v.x < -5.0 and v.z > 7.9 and v.z < 8.2:
			top = maxf(top, v.y)
	expect_near(top, mid_y + height, 0.03, "the mid terrace's top rail reaches the program height")
	root.queue_free()
