extends TestCase
## The scout's interior grey box (M29.14, #2187): the shell built from the scout program file. Every connection of the
## program has an opening in the built mesh, the player capsule (radius 0.3, height 1.75: src/player/player.tscn) passes
## through each opening and along each aisle, and the shaft has no opening to the cockpit. Probes are rays against the
## mesh's triangles, so they read the real geometry.

const SCENE: String = "res://assets/models/vehicles/scout_grey_box/scout_grey_box.tscn"
const PROGRAM: String = "res://assets/models/vehicles/scout/program.yaml"
const WORKHORSE: String = "res://assets/models/vehicles/sub_interior/program.yaml"
const CAPSULE_R: float = 0.3
const CAPSULE_H: float = 1.75
const STEP: float = 0.06
const LIFT: float = 0.03
const WALKED: Array[String] = ["lower_forward", "upper_forward", "upper_stern", "lower_stern"]

var _tri: TriangleMesh = null
var _fit: TriangleMesh = null


## A value: a number, a word, or a [a, b, ...] list of those.
func _value(raw: String) -> Variant:
	var v: String = raw.strip_edges()
	if v.begins_with("["):
		var arr: Array = []
		for t: String in v.trim_prefix("[").trim_suffix("]").split(","):
			var s: String = t.strip_edges()
			arr.append(s.to_float() if s.is_valid_float() else s)
		return arr
	if v.is_valid_float():
		return v.to_float()
	return v


func _parse(path: String) -> Dictionary:
	var out: Dictionary = {}
	var section: String = ""
	for raw: String in FileAccess.get_file_as_string(path).split("\n"):
		var line: String = raw.split("#")[0].rstrip(" \t\r")
		if line.strip_edges().is_empty():
			continue
		if not line.begins_with(" "):
			if line.ends_with(":"):
				section = line.trim_suffix(":")
				out[section] = {}
			continue
		var parts: PackedStringArray = line.strip_edges().split(":", true, 1)
		if parts.size() < 2 or section.is_empty():
			continue
		(out[section] as Dictionary)[parts[0].strip_edges()] = _value(parts[1])
	return out


## Every triangle of the meshes under the scene's child `part` ("Shell" or "Fittings"), in the scene root's frame.
func _load_triangles(part: String) -> TriangleMesh:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var faces: PackedVector3Array = PackedVector3Array()
	var stack: Array[Node] = [root.get_node(part)]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi: MeshInstance3D = n as MeshInstance3D
			var xf: Transform3D = root.global_transform.affine_inverse() * mi.global_transform
			for v: Vector3 in mi.mesh.get_faces():
				faces.append(xf * v)
		stack.append_array(n.get_children())
	root.queue_free()
	var tm: TriangleMesh = TriangleMesh.new()
	tm.create_from_faces(faces)
	return tm


func _tris() -> TriangleMesh:
	if _tri == null:
		_tri = _load_triangles("Shell")
	return _tri


func _fittings() -> TriangleMesh:
	if _fit == null:
		_fit = _load_triangles("Fittings")
	return _fit


## Is the straight line from a to b free of the shell?
func _clear(a: Vector3, b: Vector3) -> bool:
	var d: Vector3 = b - a
	var len: float = d.length()
	if len < 0.0001:
		return true
	var hit: Dictionary = _tris().intersect_ray(a, d / len)
	return hit.is_empty() or (hit["position"] as Vector3).distance_to(a) >= len


## The program's rooms by name, each [level, x0, x1, y0, y1, z0, z1], and the shaft as one more ("shaft").
func _rooms(p: Dictionary) -> Dictionary:
	var rooms: Dictionary = (p["rooms"] as Dictionary).duplicate()
	var s: Dictionary = p["shaft"]
	rooms["shaft"] = ["shaft", (s["x"] as Array)[0], (s["x"] as Array)[1], (s["y"] as Array)[0], (s["y"] as Array)[1], (s["z"] as Array)[0], (s["z"] as Array)[1]]
	return rooms


## Where a connection's opening is: the centre of its wall at the floor it is cut from, the wall's normal (always Z here:
## the shaft's hatches and the cockpit door are in walls across the length of the hull), and the floor a capsule stands on.
func _opening(p: Dictionary, id: String) -> Dictionary:
	var c: Array = (p["connections"] as Dictionary)[id]
	var rooms: Dictionary = _rooms(p)
	var wall: float = float((p["envelope"] as Dictionary)["wall_m"])
	var a: Array = rooms[c[0]]
	var b: Array = rooms[c[1]]
	if c[0] == "shaft":
		# the shaft wall on the room's side, centred on the shaft's x
		var forward: bool = float(b[6]) <= float(a[5]) + 0.01
		var zw: float = float(a[5]) - wall / 2.0 if forward else float(a[6]) + wall / 2.0
		return {"at": Vector3((float(a[1]) + float(a[2])) / 2.0, float(b[3]), zw), "floor": float(b[3])}
	# the door: through the cockpit's rear wall, from the lower forward room's floor (behind it the cockpit's floor is the hull's curve)
	return {"at": Vector3(0.0, float(b[3]), float(a[6]) + wall / 2.0), "floor": float(b[3]), "door": true}


## Can the capsule go through connection `id`? Rays along Z through its cross-section on a grid, over the wall and a margin
## each side, standing on `floor`.
func _passes(p: Dictionary, id: String) -> bool:
	var o: Dictionary = _opening(p, id)
	var at: Vector3 = o["at"]
	var fl: float = o["floor"]
	var wall: float = float((p["envelope"] as Dictionary)["wall_m"])
	var back: float = wall / 2.0 - 0.001 if o.has("door") else 0.4   # a door's cockpit side is the hull's curve: start at the wall
	var w: float = -CAPSULE_R
	while w <= CAPSULE_R + 0.0001:
		var y: float = LIFT
		while y <= CAPSULE_H:
			var q: Vector3 = Vector3(at.x + w, fl + y, at.z)
			if not _clear(q - Vector3(0, 0, back), q + Vector3(0, 0, 0.4)):
				return false
			y += STEP
		w += STEP
	return true


## Is the opening cut into a wall: a ray just outside its edge, along Z, hits.
func _has_wall_around(p: Dictionary, id: String) -> bool:
	var o: Dictionary = _opening(p, id)
	var at: Vector3 = o["at"]
	var wd: float = float((((p["connections"] as Dictionary)[id]) as Array)[2])
	var wall: float = float((p["envelope"] as Dictionary)["wall_m"])
	var q: Vector3 = at + Vector3(wd / 2.0 + 0.05, 0.8, 0)
	return not _clear(q - Vector3(0, 0, wall / 2.0 + 0.2), q + Vector3(0, 0, wall / 2.0 + 0.2))


func test_an_opening_exists_for_every_connection() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var conns: Dictionary = p["connections"]
	expect(conns.size() == 5, "the program has five connections (%d)" % conns.size())
	for id: String in conns:
		expect(_has_wall_around(p, id), "%s is cut into a wall" % id)
		expect(_passes(p, id), "%s is open for the capsule" % id)


func test_the_round_roof_and_bottom_hatches_are_open() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var h: Dictionary = p["hatches"]
	expect(float(h["diameter_m"]) >= 2.0 * CAPSULE_R, "the pressure hatch is wider than the capsule")
	var s: Dictionary = p["shaft"]
	for key: String in ["roof_hatch", "belly_hatch"]:
		var at: Vector3 = Vector3((h[key] as Array)[0], (h[key] as Array)[1], (h[key] as Array)[2])
		var up: float = 1.0 if key == "roof_hatch" else -1.0
		var edge: float = float(h["diameter_m"]) / 2.0 - 0.02
		var inside_y: float = (s["y"] as Array)[1] if up > 0.0 else (s["y"] as Array)[0] + 0.35
		for off: Vector2 in [Vector2.ZERO, Vector2(edge, 0), Vector2(-edge, 0), Vector2(0, edge), Vector2(0, -edge)]:
			var a: Vector3 = Vector3(at.x + off.x, inside_y - 0.05 * up if up > 0.0 else inside_y, at.z + off.y)
			var b: Vector3 = Vector3(at.x + off.x, at.y + 0.3 * up, at.z + off.y)
			expect(_clear(a, b), "%s is open to the sea at offset %s" % [key, str(off)])


func test_openings_are_the_programs_size() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var w: Dictionary = _parse(WORKHORSE)["clearances"]
	var cl: Dictionary = p["clearances"]
	for k: String in ["hatch_width_m", "hatch_height_m", "aisle_min_m", "head_clear_m"]:
		expect_near(float(cl[k]), float(w[k]), 0.0001, "%s matches the workhorse's" % k)
	for id: String in p["connections"]:
		var c: Array = (p["connections"] as Dictionary)[id]
		expect(float(c[2]) >= float(cl["hatch_width_m"]) and float(c[2]) >= 2.0 * CAPSULE_R, "%s is wide enough" % id)
		expect(float(c[3]) >= float(cl["hatch_height_m"]) and float(c[3]) >= CAPSULE_H, "%s is tall enough" % id)
	expect(float(cl["aisle_min_m"]) >= 2.0 * CAPSULE_R, "the aisle minimum holds the capsule")


## Where a lane of the aisle becomes walkable: the first z, from the room's front wall, at which the floor under the lane's
## three lines is the room's floor (at the front of the lower forward room the hull's belly curves up over it, and the
## floor there is the hull's slope).
func _floor_start(shell_floor: float, cx: float, half: float, z0: float, z1: float) -> float:
	var z: float = z0
	while z <= z1:
		var ok: bool = true
		for lane: float in [-1.0, 0.0, 1.0]:
			var q: Vector3 = Vector3(cx + lane * half, shell_floor + 0.5, z)
			var hit: Dictionary = _tris().intersect_ray(q, Vector3.DOWN)
			if hit.is_empty() or (hit["position"] as Vector3).y > shell_floor + 0.01:
				ok = false
		if ok:
			return z
		z += 0.05
	return z1


## Along each aisle: in every walked room, three lanes across the aisle width, from where the floor is flat to the room's far
## wall, are clear of the shell from the floor to the capsule's height.
func test_the_capsule_walks_along_every_aisle() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var rooms: Dictionary = _rooms(p)
	var wall: float = float((p["envelope"] as Dictionary)["wall_m"])
	var half: float = float((p["clearances"] as Dictionary)["aisle_min_m"]) / 2.0 - 0.01
	for room: String in WALKED:
		var r: Array = rooms[room]
		var cx: float = (float(r[1]) + float(r[2])) / 2.0
		var z0: float = float(r[5]) + wall
		var z1: float = float(r[6]) - wall
		var ck: Array = rooms["cockpit"]
		if float(r[3]) < float(ck[4]) + wall and float(r[5]) < float(ck[6]) + wall:
			z0 = maxf(z0, float(ck[6]) + wall)   # the cockpit sits over the room's front corner
		z0 = _floor_start(float(r[3]), cx, half, z0, z1)
		expect(z1 - z0 >= 0.8, "%s has an aisle at least the minimum long (%.2f m)" % [room, z1 - z0])
		for lane: float in [-1.0, 0.0, 1.0]:
			for y: float in [LIFT, 0.9, CAPSULE_H]:
				var a: Vector3 = Vector3(cx + lane * half, float(r[3]) + y, z0)
				var b: Vector3 = Vector3(cx + lane * half, float(r[3]) + y, z1)
				expect(_clear(a, b), "%s: lane %.0f at %.2f m is clear along the room" % [room, lane, y])


func test_head_clearance_on_each_level() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var rooms: Dictionary = _rooms(p)
	var head: float = float((p["clearances"] as Dictionary)["head_clear_m"])
	for room: String in WALKED:
		var r: Array = rooms[room]
		var at: Vector3 = Vector3((float(r[1]) + float(r[2])) / 2.0, float(r[3]) + LIFT, (float(r[5]) + float(r[6])) / 2.0)
		expect(_clear(at, at + Vector3(0, head - LIFT, 0)), "%s has the head clearance at its centre" % room)


## The shaft has no opening to the cockpit: flood the free space from the shaft in steps of 0.2 m, never entering the lower
## forward room (the only room the cockpit door opens to); the cockpit must stay unreached while every other room the
## shaft opens to is reached.
func test_there_is_no_opening_between_the_shaft_and_the_cockpit() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var rooms: Dictionary = _rooms(p)
	var s: Dictionary = p["shaft"]
	var step: float = 0.2
	var lf: Array = rooms["lower_forward"]
	var y_lo: float = (s["y"] as Array)[0]
	var y_hi: float = (s["y"] as Array)[1]
	var origin: Vector3 = Vector3(0.013, 0.937, -0.317)   # off the grid of the walls' planes, so no step starts on a face
	var seen: Dictionary = {}
	var parent: Dictionary = {}
	var queue: Array[Vector3i] = [Vector3i(0, 0, 0)]
	seen[Vector3i(0, 0, 0)] = true
	var dirs: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
	while not queue.is_empty():
		var cur: Vector3i = queue.pop_back()
		var here: Vector3 = origin + Vector3(cur) * step
		for d: Vector3i in dirs:
			var nxt: Vector3i = cur + d
			if seen.has(nxt):
				continue
			var q: Vector3 = origin + Vector3(nxt) * step
			if absf(q.x) > 1.7 or q.y < y_lo or q.y > y_hi or absf(q.z) > 4.2:
				continue
			if q.x >= float(lf[1]) and q.x <= float(lf[2]) and q.y >= float(lf[3]) and q.y <= float(lf[4]) and q.z >= float(lf[5]) and q.z <= float(lf[6]):
				continue
			if not _clear(here, q):
				continue
			seen[nxt] = true
			parent[nxt] = cur
			queue.append(nxt)
	for room: String in ["upper_forward", "upper_stern", "lower_stern"]:
		var r: Array = rooms[room]
		var target: Vector3 = Vector3((float(r[1]) + float(r[2])) / 2.0, float(r[3]) + 1.0, (float(r[5]) + float(r[6])) / 2.0)
		expect(_reached(seen, origin, step, target), "%s is reached from the shaft" % room)
	var ck: Array = rooms["cockpit"]
	var seat: Vector3 = Vector3((float(ck[1]) + float(ck[2])) / 2.0, float(ck[3]) + 1.0, (float(ck[5]) + float(ck[6])) / 2.0)
	var path: String = ""
	for k: Vector3i in seen:
		if (origin + Vector3(k) * step).distance_to(seat) < 0.3:
			var c: Vector3i = k
			while parent.has(c) and path.length() < 400:
				path += str(origin + Vector3(c) * step) + " "
				c = parent[c]
			break
	expect(not _reached(seen, origin, step, seat), "the cockpit is not reached from the shaft but through the lower forward room: %s" % path)


func _reached(seen: Dictionary, origin: Vector3, step: float, target: Vector3) -> bool:
	for k: Vector3i in seen:
		if (origin + Vector3(k) * step).distance_to(target) < 0.3:
			return true
	return false


func _scene_root() -> Node3D:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	return root


func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


## A hatch node for every connection of the program and the two exterior hatches, at its opening in plan, instancing the
## right hatch scene: the capsule hatch for the door and the shaft's hatches, the pressure hatch for the roof and bottom.
func test_a_hatch_node_exists_for_every_connection() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var root: Node3D = _scene_root()
	var rooms: Dictionary = _rooms(p)
	var s: Dictionary = p["shaft"]
	var count: int = 0
	for id: String in p["connections"]:
		var c: Array = (p["connections"] as Dictionary)[id]
		var n: Node3D = root.get_node_or_null("hatch_" + id) as Node3D
		expect(n != null, "%s has a hatch node" % id)
		if n == null:
			continue
		var o: Dictionary = _opening(p, id)
		var at: Vector3 = o["at"]
		expect(Vector2(n.position.x, n.position.z).distance_to(Vector2(at.x, at.z)) < 0.15, "%s is at its opening in plan" % id)
		expect(absf(n.position.y - (float(o["floor"]) + float(c[3]) / 2.0)) < 0.01, "%s is centred on its opening's height" % id)
		expect(n.scene_file_path.contains("capsule_wall_hatch"), "%s is a capsule hatch" % id)
		expect(n.get_node_or_null("Leaf") != null, "%s has a leaf" % id)
		# scaled so the clear opening (0.6 x 1.2 m) is the connection's width and height
		expect_near(n.basis.get_scale().x * 0.6, float(c[2]), 0.002, "%s fills the opening's width" % id)
		expect_near(n.basis.get_scale().y * 1.2, float(c[3]), 0.002, "%s fills the opening's height" % id)
		count += 1
	for id: String in ["roof_hatch", "belly_hatch"]:
		var n: Node3D = root.get_node_or_null("hatch_" + id) as Node3D
		expect(n != null, "%s has a hatch node" % id)
		if n == null:
			continue
		var at: Vector3 = _vec((p["hatches"] as Dictionary)[id])
		expect(Vector2(n.position.x, n.position.z).distance_to(Vector2(at.x, at.z)) < 0.01, "%s is at its opening in plan" % id)
		expect(n.scene_file_path.contains("pressure_hatch"), "%s is a pressure hatch" % id)
		expect(n.get_node_or_null("Leaf") != null, "%s has a leaf" % id)
		expect_near(n.basis.get_scale().x * 0.7, float((p["hatches"] as Dictionary)["diameter_m"]), 0.002, "%s fills the opening" % id)
		var want_y: float = float((s["y"] as Array)[1]) if id == "roof_hatch" else float((s["y"] as Array)[0])
		expect(absf(n.position.y - want_y) < 0.01, "%s is on the shaft's ceiling or floor" % id)
		count += 1
	expect(count == 7, "the scout has five connections and two exterior hatches (%d)" % count)
	expect(rooms.has("shaft"), "the shaft is a room here")
	root.queue_free()


## The cockpit has one way in, the door from the lower forward room: no connection and no hatch joins it to the shaft.
func test_the_cockpit_has_no_hatch_to_the_shaft() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var root: Node3D = _scene_root()
	var ways: int = 0
	var shaft_hatches: int = 0
	for id: String in p["connections"]:
		var c: Array = (p["connections"] as Dictionary)[id]
		if c.has("cockpit"):
			ways += 1
			expect(c.has("lower_forward") and not c.has("shaft"), "%s joins the cockpit only to the lower forward room" % id)
		if c.has("shaft") and root.get_node_or_null("hatch_" + id) != null:
			expect(not c.has("cockpit"), "no hatch joins the shaft and the cockpit")
			shaft_hatches += 1
	expect(ways == 1, "the cockpit has exactly one way in (%d)" % ways)
	expect(shaft_hatches == 4, "the shaft has four fitted hatches (%d)" % shaft_hatches)
	expect(root.get_node_or_null("hatch_door_cockpit") != null, "the cockpit door is fitted")
	root.queue_free()


## Every station position has a placeholder: a marker at the footprint's centre on the floor, and a block of the fittings mesh
## standing on it. So has each seat.
func test_every_station_and_seat_has_a_placeholder() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var rooms: Dictionary = _rooms(p)
	var root: Node3D = _scene_root()
	var spots: Dictionary = {}
	for id: String in p["stations"]:
		var st: Array = (p["stations"] as Dictionary)[id]
		var r: Array = rooms[st[0]]
		spots["station_" + id] = [Vector3((float(st[1]) + float(st[2])) / 2.0, float(r[3]), (float(st[3]) + float(st[4])) / 2.0), float(r[4])]
	var ck: Array = rooms["cockpit"]
	for id: String in ["seat_port", "seat_starboard"]:
		spots[id] = [_vec((p["seats"] as Dictionary)[id]), (_vec((p["seats"] as Dictionary)[id])).y + 1.3]   # under the dome glass
	expect(spots.size() == 10, "eight stations and two seats (%d)" % spots.size())
	for id: String in spots:
		var at: Vector3 = (spots[id] as Array)[0]
		var m: Node3D = root.get_node_or_null(id) as Node3D
		expect(m != null, "%s has a marker" % id)
		if m != null:
			expect(m.position.distance_to(at) < 0.001, "%s's marker is at its position" % id)
		var from: Vector3 = at + Vector3(0, float((spots[id] as Array)[1]) - at.y - 0.06, 0)
		var hit: Dictionary = _fittings().intersect_ray(from, Vector3.DOWN)
		expect(not hit.is_empty(), "%s has a block" % id)
		if not hit.is_empty():
			var top: float = (hit["position"] as Vector3).y - at.y
			expect(top > 0.4 and top < 2.0, "%s's block stands on its floor (top %.2f m)" % [id, top])
	root.queue_free()


## The dome's glass: from each seated eye, forward, up and to each side meet the fittings mesh before the hull does.
func test_the_dome_glass_surrounds_the_seated_eyes() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var eye_h: float = float((p["seats"] as Dictionary)["eye_height_m"])
	for id: String in ["seat_port", "seat_starboard"]:
		var sit: Vector3 = _vec((p["seats"] as Dictionary)[id])
		var eye: Vector3 = sit + Vector3(0, eye_h, 0)
		for dir: Vector3 in [Vector3(0, 0, -1), Vector3.UP, Vector3.RIGHT, Vector3.LEFT]:
			var g: Dictionary = _fittings().intersect_ray(eye, dir)
			expect(not g.is_empty(), "%s: glass %s of the eye" % [id, str(dir)])
			if not g.is_empty():
				var gd: float = (g["position"] as Vector3).distance_to(eye)
				expect(_clear(eye, eye + dir * (gd - 0.01)), "%s: nothing of the hull between the eye and the glass %s" % [id, str(dir)])
	var down: Dictionary = _fittings().intersect_ray(Vector3(0.0, 0.5, -3.3), Vector3.UP)
	expect(not down.is_empty(), "the glass arches over the cockpit")


## The ClimbTransit joins the lowest and highest shaft hatches: its path runs from the lowest hatch's floor to the highest's,
## up the shaft.
func test_the_climb_joins_the_lowest_and_highest_shaft_hatches() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var rooms: Dictionary = _rooms(p)
	var s: Dictionary = p["shaft"]
	var floors: Array[float] = []
	for id: String in p["connections"]:
		var c: Array = (p["connections"] as Dictionary)[id]
		if c[0] == "shaft":
			floors.append(float((rooms[c[1]] as Array)[3]))
	floors.sort()
	var root: Node3D = _scene_root()
	var climb: ClimbTransit = root.get_node_or_null("Climb") as ClimbTransit
	expect(climb != null, "the scene has a ClimbTransit")
	if climb != null:
		var pts: PackedVector3Array = climb.world_points()
		expect(pts.size() >= 2, "the climb has a path")
		var foot: Vector3 = pts[0]
		var head: Vector3 = pts[pts.size() - 1]
		expect_near(foot.y, floors[0], 0.01, "the foot is at the lowest shaft hatch's floor")
		expect_near(head.y, floors[floors.size() - 1], 0.01, "the head is at the highest shaft hatch's floor")
		for q: Vector3 in pts:
			expect(q.x > float((s["x"] as Array)[0]) and q.x < float((s["x"] as Array)[1]), "the climb stays in the shaft in x")
			expect(q.z > float((s["z"] as Array)[0]) and q.z < float((s["z"] as Array)[1]), "the climb stays in the shaft in z")
		expect(climb.path_length() > 2.0, "the climb is a ladder's length (%.2f m)" % climb.path_length())
		expect(climb.get_node_or_null("Grab") != null, "the climb has a grab")
	root.queue_free()


## The module plate marker is on the starboard hull at the program's centre.
func test_the_module_plate_marker_is_on_the_starboard_side() -> void:
	var p: Dictionary = _parse(PROGRAM)
	var root: Node3D = _scene_root()
	var m: Node3D = root.get_node_or_null("module_plate") as Node3D
	expect(m != null, "the module plate has a marker")
	if m != null:
		expect(m.position.distance_to(_vec((p["module_plate"] as Dictionary)["centre"])) < 0.001, "the marker is at the program's centre")
		expect(m.position.x > 0.0, "the marker is on the starboard side")
	root.queue_free()


## Colours come from the palette: the scene text has no colour literal and no material or light colour override.
func test_the_scene_holds_no_colour_literals() -> void:
	var text: String = FileAccess.get_file_as_string(SCENE)
	expect(not text.is_empty(), "the scene file reads")
	for needle: String in ["Color(", "albedo", "light_color", "material_override", "surface_material_override", "Color8"]:
		expect(not text.contains(needle), "the scene has no %s" % needle)
