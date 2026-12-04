extends TestCase
## The heavy sub's interior grey box (M30.2, #2177): the shell built from the heavy program file. Every connection of the
## program has an opening in the built mesh, and the player capsule (radius 0.3, height 1.75: src/player/player.tscn) passes
## through each opening and along each aisle. Probes are rays against the mesh's triangles, so they read the real geometry.
## M30.3 (#2178) adds the fittings: a hatch node for every connection, no door from the cockpit to the lower deck, a placeholder
## at every station, and no colour literals in the scene. The shell probes read the `Shell` mesh only, so a hatch's closed
## leaf does not count as wall.

const SCENE: String = "res://assets/models/vehicles/heavy_grey_box/heavy_grey_box.tscn"
const PROGRAM: String = "res://assets/models/vehicles/heavy/program.yaml"
const CAPSULE_R: float = 0.3
const CAPSULE_H: float = 1.75
const STEP: float = 0.06
const LIFT: float = 0.03

var _tri: TriangleMesh = null
var _fit: TriangleMesh = null


func _split_top(s: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var depth: int = 0
	var cur: String = ""
	for c: String in s:
		if c == "[" or c == "{":
			depth += 1
		elif c == "]" or c == "}":
			depth -= 1
		if c == "," and depth == 0:
			out.append(cur.strip_edges())
			cur = ""
		else:
			cur += c
	out.append(cur.strip_edges())
	return out


func _value(raw: String) -> Variant:
	var v: String = raw.strip_edges()
	if v.begins_with("["):
		var arr: Array = []
		for t: String in v.trim_prefix("[").trim_suffix("]").split(","):
			arr.append(t.strip_edges().to_float())
		return arr
	if v.begins_with("{"):
		var d: Dictionary = {}
		for item: String in _split_top(v.trim_prefix("{").trim_suffix("}")):
			var kv: PackedStringArray = item.split(":", true, 1)
			d[kv[0].strip_edges()] = _value(kv[1])
		return d
	if v.is_valid_float():
		return v.to_float()
	return v


func _parse() -> Dictionary:
	var out: Dictionary = {}
	var section: String = ""
	for raw: String in FileAccess.get_file_as_string(PROGRAM).split("\n"):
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


func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


## The axis a door's wall is normal to: the one on which its two rooms are further apart.
func _door_axis(rooms: Dictionary, c: Dictionary) -> String:
	var a: Array = rooms[c["a"]]
	var b: Array = rooms[c["b"]]
	var gx: float = maxf(a[0], b[0]) - minf(a[1], b[1])
	var gz: float = maxf(a[4], b[4]) - minf(a[5], b[5])
	return "x" if gx > gz else "z"


## Can the capsule go through the opening of connection `c`? Rays through the capsule's cross-section on a grid, along the
## wall normal (a door) or straight down (a deck hatch), over the wall or slab and a margin each side.
func _passes(p: Dictionary, c: Dictionary) -> bool:
	var at: Vector3 = _vec(c["at"])
	var rooms: Dictionary = p["compartments"]
	if c["kind"] == "door":
		var along_x: bool = _door_axis(rooms, c) == "x"
		var n: Vector3 = Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
		var s: Vector3 = Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
		var w: float = -CAPSULE_R
		while w <= CAPSULE_R + 0.0001:
			var y: float = LIFT
			while y <= CAPSULE_H:
				var p0: Vector3 = at + s * w + Vector3(0, y, 0)
				if not _clear(p0 - n * 0.4, p0 + n * 0.4):
					return false
				y += STEP
			w += STEP
		return true
	var x: float = -CAPSULE_R
	while x <= CAPSULE_R + 0.0001:
		var z: float = -CAPSULE_R
		while z <= CAPSULE_R + 0.0001:
			if Vector2(x, z).length() <= CAPSULE_R:
				var q: Vector3 = at + Vector3(x, 0, z)
				if not _clear(q + Vector3(0, -0.3, 0), q + Vector3(0, 0.3, 0)):
					return false
			z += STEP
		x += STEP
	return true


## Is there a wall or slab at the opening's position, that is, is the opening cut into something? A ray along the
## door's axis just off the opening's centre line (over its edge) must hit.
func _has_wall_around(p: Dictionary, c: Dictionary) -> bool:
	var at: Vector3 = _vec(c["at"])
	var o: Dictionary = p["openings"]
	if c["kind"] == "door":
		var along_x: bool = _door_axis(p["compartments"], c) == "x"
		var n: Vector3 = Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
		var s: Vector3 = Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
		var edge: float = float(o["door_width_m"]) * float(o["door_scale"]) / 2.0 + 0.05
		var q: Vector3 = at + s * edge + Vector3(0, 0.8, 0)
		return not _clear(q - n * 0.4, q + n * 0.4)
	var r: float = float(o["hatch_diameter_m"]) * float(o["deck_hatch_scale"]) / 2.0 + 0.05
	var q2: Vector3 = at + Vector3(r, 0, 0)
	return not _clear(q2 + Vector3(0, -0.3, 0), q2 + Vector3(0, 0.3, 0))


func test_an_opening_exists_for_every_connection() -> void:
	var p: Dictionary = _parse()
	var conns: Dictionary = p["connections"]
	var hatches: Array[Vector3] = []
	for id: String in conns:
		var c: Dictionary = conns[id]
		if c["kind"] == "deck_hatch":
			hatches.append(_vec(c["at"]))
	for id: String in conns:
		var c: Dictionary = conns[id]
		if c["kind"] == "ladder":
			var ok: bool = false
			for h: Vector3 in hatches:
				if Vector2(h.x, h.z).distance_to(Vector2((c["at"] as Array)[0], (c["at"] as Array)[2])) < 0.3:
					ok = true
			expect(ok, "ladder %s passes through a deck hatch" % id)
			continue
		expect(_has_wall_around(p, c), "%s is cut into a wall or slab" % id)
		expect(_passes(p, c), "%s is open for the capsule" % id)


func test_exterior_hatches_are_open() -> void:
	var p: Dictionary = _parse()
	var d: float = float(p["openings"]["hatch_diameter_m"]) * float(p["openings"]["wall_hatch_scale"])
	expect(d >= 2.0 * CAPSULE_R, "an exterior hatch is wide enough for the capsule")
	for id: String in p["exterior_hatches"]:
		var at: Vector3 = _vec((p["exterior_hatches"] as Dictionary)[id]["at"])
		var dir: float = float(((p["exterior_hatches"] as Dictionary)[id]["axis"] as Array)[1])
		# straight through the shell at the hatch, from inside the room to outside
		var a: Vector3 = at - Vector3(0, 0.45 * dir, 0)
		var b: Vector3 = at + Vector3(0, 0.1 * dir, 0)
		expect(_clear(a, b), "%s is open to the sea" % id)


func test_every_door_and_hatch_opening_is_the_programs_size() -> void:
	var p: Dictionary = _parse()
	var cl: Dictionary = p["clearances"]
	var o: Dictionary = p["openings"]
	expect(float(o["door_width_m"]) * float(o["door_scale"]) >= float(cl["hatch_width_m"]), "door width reaches the hatch width")
	expect(float(o["door_height_m"]) * float(o["door_scale"]) >= float(cl["hatch_height_m"]), "door height reaches the hatch height")
	expect(float(o["door_height_m"]) * float(o["door_scale"]) >= CAPSULE_H, "door is taller than the capsule")
	expect(float(cl["aisle_min_m"]) >= 2.0 * CAPSULE_R, "the aisle minimum holds the capsule")


## Along each aisle: in every room with two or more ways in, a lane of the aisle width, from each way in to the next, is
## clear of the shell from the floor to the capsule's height.
func test_the_capsule_walks_along_every_aisle() -> void:
	var p: Dictionary = _parse()
	var rooms: Dictionary = p["compartments"]
	var conns: Dictionary = p["connections"]
	var half: float = float(p["clearances"]["aisle_min_m"]) / 2.0 - 0.01
	var points: Dictionary = {}
	for id: String in conns:
		var c: Dictionary = conns[id]
		if c["kind"] == "ladder":
			continue
		var at: Vector3 = _vec(c["at"])
		for room: String in [c["a"], c["b"]]:
			var r: Array = rooms[room]
			var floor_y: float = r[2]
			var q: Vector3 = Vector3(at.x, floor_y, at.z)
			if c["kind"] == "door":
				# a point a capsule's width into the room, on the door's centre line
				var along_x: bool = _door_axis(rooms, c) == "x"
				var centre: float = (float(r[0]) + float(r[1])) / 2.0 if along_x else (float(r[4]) + float(r[5])) / 2.0
				var here: float = at.x if along_x else at.z
				var s: float = 0.5 if centre > here else -0.5
				if along_x:
					q.x = here + s
				else:
					q.z = here + s
			if not points.has(room):
				points[room] = []
			(points[room] as Array).append(q)
	var checked: int = 0
	for room: String in points:
		var pts: Array = points[room]
		if pts.size() < 2:
			continue
		for i: int in pts.size():
			for j: int in range(i + 1, pts.size()):
				var a: Vector3 = pts[i]
				var b: Vector3 = pts[j]
				var dir: Vector3 = (b - a)
				dir.y = 0.0
				if dir.length() < 0.01:
					continue
				var side: Vector3 = dir.normalized().cross(Vector3.UP) * half
				var lane: float = -1.0
				while lane <= 1.0001:
					for y: float in [LIFT, 0.9, CAPSULE_H]:
						var off: Vector3 = side * lane + Vector3(0, y, 0)
						expect(_clear(a + off, b + off), "%s: lane %.1f at %.2f m is clear from %s to %s" % [room, lane, y, str(a), str(b)])
					lane += 0.5
				checked += 1
	expect(checked >= 3, "at least three aisles were walked (%d)" % checked)


func _scene_root() -> Node3D:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	return root


## A hatch node for every door, deck hatch and exterior hatch of the program, standing at its position and instancing the
## right hatch scene; the capsule hatch for a door and the pressure hatch for the rest.
func test_a_hatch_node_exists_for_every_connection() -> void:
	var p: Dictionary = _parse()
	var root: Node3D = _scene_root()
	var count: int = 0
	var ids: Array[String] = []
	for id: String in p["connections"]:
		if (p["connections"] as Dictionary)[id]["kind"] != "ladder":
			ids.append(id)
	for id: String in p["exterior_hatches"]:
		ids.append(id)
	for id: String in ids:
		var n: Node3D = root.get_node_or_null("hatch_" + id) as Node3D
		expect(n != null, "%s has a hatch node" % id)
		if n == null:
			continue
		var at: Vector3
		var door: bool = false
		if (p["connections"] as Dictionary).has(id):
			var c: Dictionary = (p["connections"] as Dictionary)[id]
			at = _vec(c["at"])
			door = c["kind"] == "door"
		else:
			at = _vec((p["exterior_hatches"] as Dictionary)[id]["at"])
		expect(Vector2(n.position.x, n.position.z).distance_to(Vector2(at.x, at.z)) < 0.3, "%s is at its opening in plan" % id)
		expect(n.get_node_or_null("Leaf") != null, "%s has a leaf" % id)
		var path: String = n.scene_file_path
		expect(path.contains("capsule_wall_hatch") == door, "%s is a %s hatch" % [id, "capsule" if door else "pressure"])
		count += 1
	expect(count == ids.size(), "every hatch was found (%d of %d)" % [count, ids.size()])
	expect(count >= 7, "the heavy has three doors, two deck hatches and two exterior hatches (%d)" % count)
	root.queue_free()


## The cockpit is reached from the upper deck only: no connection from it to the lower deck, and no hatch node for one.
func test_the_cockpit_has_no_door_to_the_lower_deck() -> void:
	var p: Dictionary = _parse()
	var root: Node3D = _scene_root()
	var cockpit_ways: int = 0
	for id: String in p["connections"]:
		var c: Dictionary = (p["connections"] as Dictionary)[id]
		var pair: Array = [c["a"], c["b"]]
		if pair.has("cockpit"):
			cockpit_ways += 1
			expect(pair.has("upper_deck"), "%s joins the cockpit only to the upper deck" % id)
			expect(not pair.has("lower_deck"), "%s does not reach the lower deck" % id)
	expect(cockpit_ways == 1, "the cockpit has exactly one way in (%d)" % cockpit_ways)
	var lower_doors: int = 0
	for id: String in p["connections"]:
		var c: Dictionary = (p["connections"] as Dictionary)[id]
		if c["kind"] != "ladder" and [c["a"], c["b"]].has("lower_deck") and root.get_node_or_null("hatch_" + id) != null:
			expect(not [c["a"], c["b"]].has("cockpit"), "no hatch joins the cockpit and the lower deck")
			lower_doors += 1
	expect(lower_doors >= 5, "the lower deck's hatches are fitted (%d)" % lower_doors)
	root.queue_free()


## Every station position has a placeholder: a marker, and a block of the fittings mesh standing on its floor position.
func test_every_station_has_a_placeholder() -> void:
	var p: Dictionary = _parse()
	var root: Node3D = _scene_root()
	for id: String in p["stations"]:
		var at: Vector3 = _vec((p["stations"] as Dictionary)[id]["at"])
		var m: Node3D = root.get_node_or_null("station_" + id) as Node3D
		expect(m != null, "%s has a marker" % id)
		if m != null:
			expect(m.position.distance_to(at) < 0.001, "%s's marker is at its position" % id)
		var hit: Dictionary = _fittings().intersect_ray(at + Vector3(0, 2.2, 0), Vector3.DOWN)
		expect(not hit.is_empty(), "%s has a block" % id)
		if not hit.is_empty():
			var top: float = (hit["position"] as Vector3).y - at.y
			expect(top > 0.4 and top < 2.2, "%s's block stands on its floor (top %.2f m)" % [id, top])
	root.queue_free()


## The chin bubble: glass over the cockpit's full height, so the pilots look forward and down through it. A ray from the
## pilot's eye forward and one down both meet the fittings mesh before the hull.
func test_the_chin_bubble_is_glass_over_the_cockpit() -> void:
	var p: Dictionary = _parse()
	var c: Array = (p["compartments"] as Dictionary)["cockpit"]
	var eye: Vector3 = Vector3(0.0, float(c[2]) + 1.2, (float(c[4]) + float(c[5])) / 2.0)
	var fwd: Dictionary = _fittings().intersect_ray(eye, Vector3(0, 0, -1))
	expect(not fwd.is_empty() and (fwd["position"] as Vector3).z < float(c[4]) + 0.01, "the glass is in front of the pilots")
	var down: Dictionary = _fittings().intersect_ray(eye, Vector3.DOWN)
	expect(not down.is_empty() and (down["position"] as Vector3).y < float(c[2]) + 0.01, "the glass is below the pilots")
	var up: Dictionary = _fittings().intersect_ray(eye, Vector3.UP)
	expect(not up.is_empty() and (up["position"] as Vector3).y > float(c[3]) - 0.01, "the glass reaches the cockpit's ceiling")


## Colours come from the palette: the scene text has no colour literal and no material or light colour override.
func test_the_scene_holds_no_colour_literals() -> void:
	var text: String = FileAccess.get_file_as_string(SCENE)
	expect(not text.is_empty(), "the scene file reads")
	for needle: String in ["Color(", "albedo", "light_color", "material_override", "surface_material_override", "Color8"]:
		expect(not text.contains(needle), "the scene has no %s" % needle)
