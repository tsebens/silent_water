extends TestCase
## The scout exterior's program file (M29.1, #2094): the envelope, dome, hatches and lights the cadkit scenes and the
## interior grey box build on. Godot cannot read YAML, so this parses the small subset the file uses: `section:`
## headings and indented `key: value` lines, values being numbers or [a, b, c] lists of numbers.

const SCOUT: String = "res://assets/models/vehicles/scout/program.yaml"
const WORKHORSE: String = "res://assets/models/vehicles/sub_interior/program.yaml"


## Returns {section: {key: raw value String}}, and fills `dups` with every "section.key" seen twice.
func _parse(path: String, dups: Array[String] = []) -> Dictionary:
	var out: Dictionary = {}
	var section: String = ""
	for raw: String in FileAccess.get_file_as_string(path).split("\n"):
		var line: String = raw.split("#")[0].rstrip(" \t\r")
		if line.strip_edges().is_empty():
			continue
		if not line.begins_with(" "):
			if line.ends_with(":"):
				section = line.trim_suffix(":")
				if not out.has(section):
					out[section] = {}
			continue
		var parts: PackedStringArray = line.strip_edges().split(":", true, 1)
		if parts.size() < 2 or section.is_empty():
			continue
		var key: String = parts[0].strip_edges()
		if (out[section] as Dictionary).has(key):
			dups.append("%s.%s" % [section, key])
		(out[section] as Dictionary)[key] = parts[1].strip_edges()
	return out


func _num(v: String) -> float:
	return v.to_float()


func _vec(v: String) -> Vector3:
	var p: PackedStringArray = v.trim_prefix("[").trim_suffix("]").split(",")
	return Vector3(p[0].to_float(), p[1].to_float(), p[2].to_float())


func test_file_parses_with_every_section() -> void:
	var p: Dictionary = _parse(SCOUT)
	for s: String in ["envelope", "profile", "dome", "seats", "hatches", "module_plate", "pods", "stern_duct", "arm_mount", "lights", "plates", "clearances", "levels", "shaft", "rooms", "stations", "connections"]:
		expect(p.has(s) and not (p[s] as Dictionary).is_empty(), "section %s is present" % s)


func test_envelope_dimensions() -> void:
	var e: Dictionary = _parse(SCOUT)["envelope"]
	var length: float = _num(e["length_m"])
	var width: float = _num(e["width_m"])
	var belly: float = _num(e["belly_height_m"])
	expect(length >= 7.5 and length <= 8.5, "length %.2f m is 7.5 to 8.5" % length)
	expect(width >= 3.3 and width <= 3.7, "width %.2f m is 3.3 to 3.7 (scaled with the taller hull, #2260)" % width)
	var hull: Dictionary = _parse(WORKHORSE)["hull"]
	expect(length < _num(hull["length_m"]) and width < _num(hull["width_m"]), "still shorter and narrower than the workhorse")
	expect(belly >= 4.2 and belly <= 4.8, "belly height %.2f m is 4.2 to 4.8" % belly)
	expect_near(_num(e["top_y_m"]) - _num(e["belly_y_m"]), belly, 0.001, "top and belly levels give the belly height")


func test_profile_is_level_on_top_with_a_high_tail_and_deep_belly() -> void:
	var prof: Dictionary = _parse(SCOUT)["profile"]
	var z_prev: float = -INF
	var min_bottom: float = INF
	var max_w: float = 0.0
	var keys: Array = prof.keys()
	for k: String in keys:
		var st: PackedFloat64Array = PackedFloat64Array()
		for t: String in (prof[k] as String).trim_prefix("[").trim_suffix("]").split(","):
			st.append(t.to_float())
		expect(st[0] > z_prev, "station %s runs bow to stern" % k)
		z_prev = st[0]
		min_bottom = minf(min_bottom, st[2])
		max_w = maxf(max_w, st[3] * 2.0)
	var first: PackedStringArray = (prof[keys[0]] as String).trim_prefix("[").trim_suffix("]").split(",")
	var last: PackedStringArray = (prof[keys[keys.size() - 1]] as String).trim_prefix("[").trim_suffix("]").split(",")
	expect(last[2].to_float() > min_bottom + 1.0, "the tail's bottom is well above the belly")
	expect(last[3].to_float() < 0.6, "the tail is narrow")
	expect(first[0].to_float() < -3.9, "profile starts at the bow")
	expect_near(max_w, _num((_parse(SCOUT)["envelope"] as Dictionary)["width_m"]), 0.001, "widest station is the envelope width")


func test_dome_is_in_the_forward_third() -> void:
	var p: Dictionary = _parse(SCOUT)
	var length: float = _num((p["envelope"] as Dictionary)["length_m"])
	var d: Dictionary = p["dome"]
	var ring: Vector3 = _vec(d["ring_centre"])
	var tip_z: float = ring.z - _num(d["diameter_m"]) * 0.5
	expect(ring.z < -length * 0.5 + length / 3.0, "ring centre z %.2f is in the forward third" % ring.z)
	expect(tip_z >= -length * 0.5 - 0.001, "the dome's tip stays inside the bow")
	expect_near(ring.x, 0.0, 0.0001, "dome on the centreline")


func test_hatches_on_the_centreline() -> void:
	var h: Dictionary = _parse(SCOUT)["hatches"]
	for k: String in ["roof_hatch", "belly_hatch"]:
		expect_near(_vec(h[k]).x, 0.0, 0.0001, "%s on the centreline" % k)
	expect(_vec(h["roof_hatch"]).y > _vec(h["belly_hatch"]).y, "roof hatch above the belly hatch")


func test_light_names_are_unique() -> void:
	var dups: Array[String] = []
	var lights: Dictionary = _parse(SCOUT, dups)["lights"]
	expect(dups.is_empty(), "no repeated keys (%s)" % str(dups))
	expect(lights.size() >= 5, "dome work lights and navigation lights are listed")
	var has_dome: bool = false
	for k: String in lights:
		expect(k.begins_with("Light_"), "%s is named Light_*" % k)
		has_dome = has_dome or k.begins_with("Light_Dome_")
	expect(has_dome, "there are Light_Dome_* lights")


func test_seats_sit_at_the_workhorse_eye_height() -> void:
	var s: Dictionary = _parse(SCOUT)["seats"]
	var work_eye: float = _num((_parse(WORKHORSE)["dome"] as Dictionary)["eye_height_m"])
	expect_near(_num(s["eye_height_m"]), work_eye, 0.0001, "scout seated eye height equals the workhorse's %.2f m" % work_eye)
	var d: Dictionary = _parse(SCOUT)["dome"]
	var port: Vector3 = _vec(s["seat_port"])
	var star: Vector3 = _vec(s["seat_starboard"])
	expect(port.x < 0.0 and star.x > 0.0, "two seats side by side, port and starboard")
	expect_near(port.y, star.y, 0.0001, "seats at one height")
	expect_near(port.y, _num(d["floor_y_m"]), 0.0001, "seats on the cockpit floor")
	var eye_y: float = port.y + work_eye
	var centre_y: float = _vec(d["ring_centre"]).y
	expect_near(eye_y - centre_y, _num(d["centre_below_eye_m"]), 0.005, "eye sits centre_below_eye_m above the dome's centre")


# ---- Interior (M29.13, #2186) ----

func _list(v: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for t: String in v.trim_prefix("[").trim_suffix("]").split(","):
		out.append(t.strip_edges())
	return out


func _range(v: String) -> Vector2:
	var l: PackedStringArray = _list(v)
	return Vector2(l[0].to_float(), l[1].to_float())


func _clear() -> Dictionary:
	var out: Dictionary = {}
	for k: String in ["aisle_min_m", "head_clear_m", "hatch_width_m", "hatch_height_m"]:
		out[k] = _num((_parse(WORKHORSE)["clearances"] as Dictionary)[k])
	return out


## room id -> {level, x: Vector2, y: Vector2, z: Vector2}
func _rooms() -> Dictionary:
	var out: Dictionary = {}
	var r: Dictionary = _parse(SCOUT)["rooms"]
	for k: String in r:
		var l: PackedStringArray = _list(r[k])
		out[k] = {"level": l[0], "x": Vector2(l[1].to_float(), l[2].to_float()), "y": Vector2(l[3].to_float(), l[4].to_float()), "z": Vector2(l[5].to_float(), l[6].to_float())}
	return out


func test_scout_clearances_match_the_workhorse() -> void:
	var c: Dictionary = _parse(SCOUT)["clearances"]
	var work: Dictionary = _clear()
	for k: String in work:
		expect_near(_num(c[k]), work[k], 0.0001, "%s equals the workhorse's" % k)


func test_each_level_has_head_clearance() -> void:
	var p: Dictionary = _parse(SCOUT)
	var work: Dictionary = _clear()
	var lv: Dictionary = p["levels"]
	var env: Dictionary = p["envelope"]
	var lower: float = _num(lv["lower_floor_y_m"])
	var upper: float = _num(lv["upper_floor_y_m"])
	var roof_in: float = _num(env["top_y_m"]) - _num(env["wall_m"])
	expect(upper - _num(lv["slab_m"]) - lower >= work["head_clear_m"], "lower level clear %.2f m" % (upper - _num(lv["slab_m"]) - lower))
	expect(roof_in - upper >= work["head_clear_m"], "upper level clear %.2f m under the roof" % (roof_in - upper))
	var rooms: Dictionary = _rooms()
	for id: String in rooms:
		var room: Dictionary = rooms[id]
		var level: String = room["level"]
		if level != "lower" and level != "upper":
			continue
		var floor_y: float = lower if level == "lower" else upper
		expect_near((room["y"] as Vector2).x, floor_y, 0.0001, "%s floor is its level's floor" % id)
		expect((room["y"] as Vector2).y - (room["y"] as Vector2).x >= work["head_clear_m"], "%s has head clearance" % id)
		expect((room["y"] as Vector2).y <= roof_in + 0.0001, "%s stays under the roof" % id)


func test_shaft_runs_from_roof_hatch_to_bottom_hatch() -> void:
	var p: Dictionary = _parse(SCOUT)
	var sh: Dictionary = p["shaft"]
	var h: Dictionary = p["hatches"]
	var wall: float = _num((p["envelope"] as Dictionary)["wall_m"])
	var y: Vector2 = _range(sh["y"])
	var roof: Vector3 = _vec(h["roof_hatch"])
	var belly: Vector3 = _vec(h["belly_hatch"])
	expect_near(y.y, roof.y - wall, 0.0001, "shaft top meets the roof hatch")
	expect_near(y.x, belly.y + wall, 0.0001, "shaft foot meets the bottom hatch")
	var x: Vector2 = _range(sh["x"])
	var z: Vector2 = _range(sh["z"])
	expect(roof.x >= x.x and roof.x <= x.y and roof.z >= z.x and roof.z <= z.y, "roof hatch is inside the shaft's plan")
	expect(belly.z >= z.x and belly.z <= z.y, "bottom hatch is inside the shaft's plan")
	expect(x.y - x.x >= _num(h["diameter_m"]) and z.y - z.x >= _num(h["diameter_m"]), "shaft is wide enough for the round hatch")
	expect(z.y < 0.5 and z.x > -1.5, "shaft sits amidships, a little aft of the old centre")


func test_connection_graph() -> void:
	var p: Dictionary = _parse(SCOUT)
	var work: Dictionary = _clear()
	var rooms: Dictionary = _rooms()
	var cons: Dictionary = p["connections"]
	var links: Dictionary = {}
	for k: String in cons:
		var l: PackedStringArray = _list(cons[k])
		var a: String = l[0]
		var b: String = l[1]
		expect((a == "shaft" or rooms.has(a)) and (b == "shaft" or rooms.has(b)), "%s joins known spaces" % k)
		expect(l[2].to_float() >= work["hatch_width_m"], "%s is at least hatch_width_m wide" % k)
		expect(l[3].to_float() >= work["hatch_height_m"], "%s is at least hatch_height_m high" % k)
		for pair: Array in [[a, b], [b, a]]:
			if not links.has(pair[0]):
				links[pair[0]] = []
			(links[pair[0]] as Array).append(pair[1])
	expect(links.get("cockpit", []) == ["lower_forward"], "the cockpit connects only to the lower forward room")
	for id: String in rooms:
		if id == "cockpit" or id == "tail":
			continue
		expect(links.get(id, []) == ["shaft"] or (id == "lower_forward" and (links[id] as Array).size() == 2 and (links[id] as Array).has("shaft")), "%s connects only to the shaft%s" % [id, " (and the cockpit)" if id == "lower_forward" else ""])
	expect(not links.has("tail"), "the tail has no access")
	var wall_z: float = (rooms["cockpit"]["z"] as Vector2).y
	expect(wall_z <= _vec((p["dome"] as Dictionary)["ring_centre"]).z + 0.5, "the cockpit wall sits toward the dome")


func test_stations_do_not_overlap_and_leave_aisles() -> void:
	var work: Dictionary = _clear()
	var rooms: Dictionary = _rooms()
	var st: Dictionary = _parse(SCOUT)["stations"]
	var boxes: Dictionary = {}
	for k: String in st:
		var l: PackedStringArray = _list(st[k])
		var room: Dictionary = rooms[l[0]]
		var b: Rect2 = Rect2(l[1].to_float(), l[3].to_float(), l[2].to_float() - l[1].to_float(), l[4].to_float() - l[3].to_float())
		var rx: Vector2 = room["x"]
		var rz: Vector2 = room["z"]
		expect(b.position.x >= rx.x - 0.0001 and b.end.x <= rx.y + 0.0001 and b.position.y >= rz.x - 0.0001 and b.end.y <= rz.y + 0.0001, "%s is inside %s" % [k, l[0]])
		boxes[k] = {"rect": b, "room": l[0], "level": room["level"]}
	var ids: Array = boxes.keys()
	for i: int in ids.size():
		for j: int in range(i + 1, ids.size()):
			var a: Dictionary = boxes[ids[i]]
			var c: Dictionary = boxes[ids[j]]
			if a["level"] == c["level"]:
				expect(not (a["rect"] as Rect2).intersects(c["rect"] as Rect2), "%s and %s footprints do not overlap" % [ids[i], ids[j]])
	for id: String in rooms:
		var room: Dictionary = rooms[id]
		if room["level"] == "none" or room["level"] == "seated":
			continue
		var rx: Vector2 = room["x"]
		var rz: Vector2 = room["z"]
		expect(rx.y - rx.x >= work["aisle_min_m"], "%s is wider than an aisle" % id)
		var z: float = rz.x
		while z <= rz.y:
			var gaps: Array[Vector2] = [rx]
			for k: String in boxes:
				var bx: Dictionary = boxes[k]
				var r: Rect2 = bx["rect"]
				if bx["room"] != id or z < r.position.y or z > r.end.y:
					continue
				var next: Array[Vector2] = []
				for g: Vector2 in gaps:
					if r.end.x <= g.x or r.position.x >= g.y:
						next.append(g)
						continue
					if r.position.x > g.x:
						next.append(Vector2(g.x, r.position.x))
					if r.end.x < g.y:
						next.append(Vector2(r.end.x, g.y))
				gaps = next
			var best: float = 0.0
			for g: Vector2 in gaps:
				best = maxf(best, g.y - g.x)
			expect(best >= work["aisle_min_m"] - 0.0001, "%s keeps an aisle at z %.2f (%.2f m)" % [id, z, best])
			z += 0.1


func _nums(v: String) -> PackedFloat64Array:
	var out: PackedFloat64Array = PackedFloat64Array()
	for t: String in v.trim_prefix("[").trim_suffix("]").split(","):
		out.append(t.to_float())
	return out


func test_plates_name_each_seam_and_drop_rings_and_strakes() -> void:
	var pl: Dictionary = _parse(SCOUT)["plates"]
	expect(not pl.has("rings") and not pl.has("strakes"), "the rings and strakes grid is gone")
	for k: String in ["seam_dome_collar", "seam_roof_edge", "seam_belly_line", "seam_centreline", "seam_side_bay", "seam_tail_break"]:
		expect(pl.has(k), "the seam %s is listed" % k)
	expect(_nums(pl["seam_dome_collar"]).size() == 3, "dome collar: z, y, tilt")
	expect(_nums(pl["seam_roof_edge"]).size() == 3 and _nums(pl["seam_belly_line"]).size() == 3, "edge seams: angle, z0, z1")
	expect(_nums(pl["seam_centreline"]).size() == 2 and _nums(pl["seam_side_bay"]).size() == 3 and _nums(pl["seam_tail_break"]).size() == 1, "centreline, bay and tail break arguments")
	var roof: PackedFloat64Array = _nums(pl["seam_roof_edge"])
	expect(roof[1] < roof[2], "the roof edge runs bow to tail")


func test_plate_grooves_and_wells_meet_the_arc_limits() -> void:
	var pl: Dictionary = _parse(SCOUT)["plates"]
	expect(_num(pl["groove_width_m"]) >= 0.015, "groove width at least 15 mm")
	expect(_num(pl["well_diameter_m"]) >= 0.04, "well diameter at least 40 mm")
	expect(_num(pl["well_depth_m"]) > 0.0 and _num(pl["groove_depth_m"]) > 0.0, "grooves and wells are recessed")
	var count: int = int(_num(pl["well_count"]))
	expect(count >= 6 and count <= 12, "6 to 12 wells a run (%d)" % count)
	expect(count * 6 <= 150, "6 runs stay within 150 wells (%d)" % (count * 6))
	expect(_num(pl["well_pitch_m"]) > 2.0 * _num(pl["well_diameter_m"]), "wells are spaced apart, not touching")
	var z: PackedFloat64Array = _nums(pl["seam_tail_break"])
	var tail: float = _num((_parse(SCOUT)["stern_duct"] as Dictionary)["centre"].split(",")[2].trim_suffix("]"))
	expect(z[0] < tail - 0.5, "the tail break is ahead of the stern duct")
