extends TestCase
## The heavy sub's program file (M30.1, #2176): hull envelope, decks, compartments, stations and the door graph the grey box
## builds on. Godot cannot read YAML, so this parses the small subset the file uses: `section:` headings and indented
## `key: value` lines, where a value is a number, a word, a [a, b, c] list, or a {k: v, ...} flow map of those.

const HEAVY: String = "res://assets/models/vehicles/heavy/program.yaml"
const WORKHORSE: String = "res://assets/models/vehicles/sub_interior/program.yaml"
const DECK_GAP_MAX: float = 0.25


## A `key: number` line of the workhorse file (its other sections use YAML this parser does not read), first match.
func _workhorse(key: String) -> float:
	for raw: String in FileAccess.get_file_as_string(WORKHORSE).split("\n"):
		var line: String = raw.split("#")[0].strip_edges()
		if line.begins_with(key + ":"):
			return line.trim_prefix(key + ":").strip_edges().to_float()
	return NAN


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


## Returns {section: {key: value}}.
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


func _sec(name: String) -> Dictionary:
	return _parse(HEAVY)[name]


func _overlap(a0: float, a1: float, b0: float, b1: float) -> float:
	return minf(a1, b1) - maxf(a0, b0)


## The gap between two intervals (negative: they overlap by that much).
func _gap(a0: float, a1: float, b0: float, b1: float) -> float:
	return maxf(a0, b0) - minf(a1, b1)


func test_file_parses_with_every_section() -> void:
	var p: Dictionary = _parse(HEAVY)
	for s: String in ["envelope", "clearances", "openings", "profile", "wings", "decks", "compartments", "stations", "connections", "exterior_hatches", "mounts"]:
		expect(p.has(s) and not (p[s] as Dictionary).is_empty(), "section %s is present" % s)


func test_hull_size_and_wall() -> void:
	var e: Dictionary = _sec("envelope")
	var length: float = e["length_m"]
	var span: float = e["wingspan_m"]
	expect(length >= 12.5 and length <= 13.5, "hull length %.2f m is 12.5 to 13.5" % length)
	expect(span >= 10.5 and span <= 11.5, "wingspan %.2f m is 10.5 to 11.5" % span)
	expect(float(e["wall_m"]) > 0.12, "wall is thicker than the workhorse's 0.12 m")
	var work_wall: float = _workhorse("wall_m")
	expect(float(e["wall_m"]) > work_wall, "wall exceeds the workhorse's %.2f m" % work_wall)
	expect_near(float(e["top_y_m"]) - float(e["bottom_y_m"]), float(e["height_m"]), 0.001, "top and bottom give the height")
	expect(length > _workhorse("length_m"), "longer than the workhorse")


func test_clearances_match_the_workhorse() -> void:
	var c: Dictionary = _sec("clearances")
	for k: String in ["head_clear_m", "aisle_min_m", "hatch_width_m", "hatch_height_m"]:
		expect_near(float(c[k]), _workhorse(k), 0.0001, "%s equals the workhorse's" % k)


func test_decks_give_head_clearance_and_the_bay_is_the_only_lower_room() -> void:
	var comps: Dictionary = _sec("compartments")
	var head: float = (_sec("clearances"))["head_clear_m"]
	for id: String in ["upper_deck", "lower_deck"]:
		var b: Array = comps[id]
		expect(float(b[3]) - float(b[2]) >= head - 0.0001, "%s is at least %.1f m high" % [id, head])
	var lower_floor: float = (_sec("decks"))["lower_floor_y"]
	var below: Array[String] = []
	for id: String in comps:
		if float((comps[id] as Array)[3]) <= lower_floor:
			below.append(id)
	expect(below == ["hatch_bay"], "the hatch bay alone lies below the lower deck (%s)" % str(below))
	var upper_floor: float = (_sec("decks"))["upper_floor_y"]
	expect(float((comps["upper_deck"] as Array)[2]) >= upper_floor - 0.0001, "upper deck sits on its floor level")
	expect(float((comps["upper_deck"] as Array)[2]) - float((comps["lower_deck"] as Array)[3]) >= float((_sec("envelope"))["deck_slab_m"]) - 0.0001, "a slab lies between the decks")


func _joined(conns: Dictionary, a: String, b: String) -> bool:
	for k: String in conns:
		var c: Dictionary = conns[k]
		if (c["a"] == a and c["b"] == b) or (c["a"] == b and c["b"] == a):
			return true
	return false


func _neighbours(conns: Dictionary, id: String) -> Array[String]:
	var out: Array[String] = []
	for k: String in conns:
		var c: Dictionary = conns[k]
		if c["a"] == id and not out.has(c["b"]):
			out.append(c["b"])
		elif c["b"] == id and not out.has(c["a"]):
			out.append(c["a"])
	out.sort()
	return out


func test_door_graph_follows_the_corrections() -> void:
	var conns: Dictionary = _sec("connections")
	expect(str(_neighbours(conns, "cockpit")) == str(["upper_deck"]), "the cockpit connects only to the upper deck")
	for id: String in ["wing_port", "wing_starboard", "engineering", "hatch_bay"]:
		expect(str(_neighbours(conns, id)) == str(["lower_deck"]), "%s connects only to the lower deck" % id)
	var kinds: Array[String] = []
	for k: String in conns:
		var c: Dictionary = conns[k]
		if (c["a"] == "upper_deck" and c["b"] == "lower_deck") or (c["a"] == "lower_deck" and c["b"] == "upper_deck"):
			kinds.append(c["kind"])
	expect(kinds.has("ladder") and kinds.has("deck_hatch"), "the decks join by a ladder and a deck hatch (%s)" % str(kinds))
	for k: String in conns:
		expect(["door", "deck_hatch", "ladder"].has((conns[k] as Dictionary)["kind"]), "%s has a known kind" % k)


func test_every_shared_boundary_is_a_door_or_deck_hatch() -> void:
	var comps: Dictionary = _sec("compartments")
	var conns: Dictionary = _sec("connections")
	var ids: Array = comps.keys()
	for i: int in ids.size():
		for j: int in range(i + 1, ids.size()):
			var a: Array = comps[ids[i]]
			var b: Array = comps[ids[j]]
			var gaps: Array[float] = [_gap(a[0], a[1], b[0], b[1]), _gap(a[2], a[3], b[2], b[3]), _gap(a[4], a[5], b[4], b[5])]
			var touching: int = 0
			var overlapping: int = 0
			for g: float in gaps:
				if g < 0.0:
					overlapping += 1
				elif g <= DECK_GAP_MAX:
					touching += 1
			var shared: bool = overlapping == 2 and touching == 1
			var overlap3: bool = overlapping == 3
			expect(not overlap3, "%s and %s do not overlap" % [ids[i], ids[j]])
			if shared:
				var joined: bool = false
				for k: String in conns:
					var c: Dictionary = conns[k]
					if _joined({k: c}, ids[i], ids[j]) and ["door", "deck_hatch"].has(c["kind"]):
						joined = true
				expect(joined, "%s and %s share a boundary, so a door or deck hatch joins them" % [ids[i], ids[j]])
	for k: String in conns:
		var c: Dictionary = conns[k]
		expect(comps.has(c["a"]) and comps.has(c["b"]), "%s joins known compartments" % k)


func test_crew_stations_and_fixtures() -> void:
	var st: Dictionary = _sec("stations")
	var comps: Dictionary = _sec("compartments")
	var cockpit_seats: int = 0
	var jump: int = 0
	var lockers: int = 0
	for k: String in st:
		var s: Dictionary = st[k]
		var box: Array = comps[s["compartment"]]
		var at: Array = s["at"]
		expect(float(at[0]) >= float(box[0]) and float(at[0]) <= float(box[1]) and float(at[1]) >= float(box[2]) - 0.0001 and float(at[1]) <= float(box[3]) and float(at[2]) >= float(box[4]) and float(at[2]) <= float(box[5]), "%s is inside %s" % [k, s["compartment"]])
		if s["compartment"] == "cockpit" and s["kind"] == "seat":
			cockpit_seats += 1
		if k.begins_with("jump_seat_"):
			jump += 1
		if k.begins_with("suit_locker_"):
			lockers += 1
	expect(cockpit_seats == 2, "two cockpit seats")
	expect(jump == 4, "four jump seats")
	expect(lockers == 4, "four suit lockers")
	for k: String in ["map_table", "sonar_desk", "life_support", "science", "cargo_stowage", "generator", "batteries", "breaker_panel", "spare_breakers", "ballast_backup", "bilge_pumps"]:
		expect(st.has(k), "station %s is placed" % k)
	var keys: Array = st.keys()
	for i: int in keys.size():
		for j: int in range(i + 1, keys.size()):
			var a: Dictionary = st[keys[i]]
			var b: Dictionary = st[keys[j]]
			if a["compartment"] != b["compartment"]:
				continue
			var ax: float = (a["at"] as Array)[0]
			var az: float = (a["at"] as Array)[2]
			var bx: float = (b["at"] as Array)[0]
			var bz: float = (b["at"] as Array)[2]
			var fa: Array = a["footprint"]
			var fb: Array = b["footprint"]
			var ox: float = _overlap(ax - float(fa[1]) / 2.0, ax + float(fa[1]) / 2.0, bx - float(fb[1]) / 2.0, bx + float(fb[1]) / 2.0)
			var oz: float = _overlap(az - float(fa[0]) / 2.0, az + float(fa[0]) / 2.0, bz - float(fb[0]) / 2.0, bz + float(fb[0]) / 2.0)
			expect(not (ox > 0.0 and oz > 0.0), "%s and %s footprints do not overlap" % [keys[i], keys[j]])


func test_mounts_and_exterior_hatches() -> void:
	var m: Dictionary = _sec("mounts")
	var major: int = 0
	var minor: int = 0
	for k: String in m:
		var kind: String = (m[k] as Dictionary)["kind"]
		if kind == "major":
			major += 1
			expect((m[k] as Dictionary).has("compartment"), "%s is in a wing room" % k)
		elif kind == "minor":
			minor += 1
			expect(not (m[k] as Dictionary).has("compartment"), "%s is an exterior anchor only" % k)
	expect(major == 2, "2 major mounts")
	expect(minor == 2, "2 minor mounts")
	var h: Dictionary = _sec("exterior_hatches")
	expect(h.has("top_hatch") and h.has("bottom_hatch"), "top and bottom hatches are listed")
	expect((h["top_hatch"] as Dictionary)["compartment"] == "upper_deck", "the top hatch is on the upper deck")
	expect((h["bottom_hatch"] as Dictionary)["compartment"] == "hatch_bay", "the bottom hatch is in the hatch bay")


func test_scaled_openings_meet_the_clearances() -> void:
	var o: Dictionary = _sec("openings")
	var c: Dictionary = _sec("clearances")
	var w: float = float(o["door_width_m"]) * float(o["door_scale"])
	var hh: float = float(o["door_height_m"]) * float(o["door_scale"])
	expect(w >= float(c["hatch_width_m"]) - 0.0001, "scaled door width %.2f m reaches %.2f m" % [w, c["hatch_width_m"]])
	expect(hh >= float(c["hatch_height_m"]) - 0.0001, "scaled door height %.2f m reaches %.2f m" % [hh, c["hatch_height_m"]])
	for s: String in ["deck_hatch_scale", "wall_hatch_scale"]:
		var d: float = float(o["hatch_diameter_m"]) * float(o[s])
		expect(d >= float(c["hatch_width_m"]) - 0.0001, "%s opening %.2f m reaches the hatch width" % [s, d])


func test_door_sills_are_level_with_both_floors() -> void:
	var conns: Dictionary = _sec("connections")
	var comps: Dictionary = _sec("compartments")
	for k: String in conns:
		var c: Dictionary = conns[k]
		if c["kind"] != "door":
			continue
		var sill: float = (c["at"] as Array)[1]
		for side: String in ["a", "b"]:
			var floor_y: float = (comps[c[side]] as Array)[2]
			expect_near(sill, floor_y, 0.001, "%s sill is level with the %s floor" % [k, c[side]])


## The plan rectangle in front of a door on one side of its wall: the opening's width across, APPROACH_M deep.
const APPROACH_M: float = 0.4


func test_no_station_blocks_a_door_approach() -> void:
	var conns: Dictionary = _sec("connections")
	var comps: Dictionary = _sec("compartments")
	var st: Dictionary = _sec("stations")
	var o: Dictionary = _sec("openings")
	var half: float = float(o["door_width_m"]) * float(o["door_scale"]) / 2.0
	for k: String in conns:
		var c: Dictionary = conns[k]
		if c["kind"] != "door":
			continue
		var at: Array = c["at"]
		var dx: float = at[0]
		var dz: float = at[2]
		for side: String in ["a", "b"]:
			var box: Array = comps[c[side]]
			# The wall lies on the x faces (wing doors) or the z faces (the others); the room is on the box's side of it.
			var x_wall: bool = absf(dx) > 1.6
			var rect: Array[float] = []
			if x_wall:
				var dir: float = 1.0 if (float(box[0]) + float(box[1])) / 2.0 > dx else -1.0
				rect = [minf(dx, dx + dir * APPROACH_M), maxf(dx, dx + dir * APPROACH_M), dz - half, dz + half]
			else:
				var dirz: float = 1.0 if (float(box[4]) + float(box[5])) / 2.0 > dz else -1.0
				rect = [dx - half, dx + half, minf(dz, dz + dirz * APPROACH_M), maxf(dz, dz + dirz * APPROACH_M)]
			for sk: String in st:
				var s: Dictionary = st[sk]
				if s["compartment"] != c[side]:
					continue
				var sat: Array = s["at"]
				var fp: Array = s["footprint"]
				var sx: float = sat[0]
				var sz: float = sat[2]
				var ox: float = _overlap(sx - float(fp[1]) / 2.0, sx + float(fp[1]) / 2.0, rect[0], rect[1])
				var oz: float = _overlap(sz - float(fp[0]) / 2.0, sz + float(fp[0]) / 2.0, rect[2], rect[3])
				expect(not (ox > 0.0 and oz > 0.0), "%s does not block %s from the %s side" % [sk, k, c[side]])
