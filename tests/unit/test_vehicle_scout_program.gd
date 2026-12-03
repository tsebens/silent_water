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
	for s: String in ["envelope", "profile", "dome", "seats", "hatches", "module_plate", "pods", "stern_duct", "arm_mount", "lights", "plates"]:
		expect(p.has(s) and not (p[s] as Dictionary).is_empty(), "section %s is present" % s)


func test_envelope_dimensions() -> void:
	var e: Dictionary = _parse(SCOUT)["envelope"]
	var length: float = _num(e["length_m"])
	var width: float = _num(e["width_m"])
	var belly: float = _num(e["belly_height_m"])
	expect(length >= 7.5 and length <= 8.5, "length %.2f m is 7.5 to 8.5" % length)
	expect(width >= 2.7 and width <= 3.3, "width %.2f m is 2.7 to 3.3" % width)
	expect(belly >= 2.6 and belly <= 3.0, "belly height %.2f m is 2.6 to 3.0" % belly)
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
