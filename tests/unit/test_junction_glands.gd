extends TestCase
## Gland table, gland assignment and facing in the junction layout.

const N: int = 101
const SCENES: Array[String] = [
	"res://assets/models/facilities/field_junction/field_junction.tscn",
	"res://assets/models/facilities/trunk_junction/trunk_junction.tscn",
	"res://assets/models/facilities/hub_junction/hub_junction.tscn",
	"res://assets/models/facilities/power_plant/power_plant.tscn",
]


func _sites(seed_value: int, count: int) -> Array[TerrainPlacement.Placed]:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var out: Array[TerrainPlacement.Placed] = []
	for k: int in range(count):
		var s: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
		s.id = StringName("site_%d" % k)
		s.x = rng.randf_range(-400.0, 400.0)
		s.z = rng.randf_range(-400.0, 400.0)
		s.y = -100.0
		out.append(s)
	return out


func _layout(seed_value: int, count: int) -> JunctionLayout.Result:
	var g: TerrainGrid = TerrainGrid.create(N, N, 10.0, -100.0)
	return JunctionLayout.layout(_sites(seed_value, count), g, NetworkTuning.new(), seed_value)


func _line_heading(res: JunctionLayout.Result, j: NetworkJunction, line_id: int) -> float:
	var d: Vector3 = JunctionLayout._line_target(res, j, line_id) - j.position
	return atan2(d.x, d.z)


func test_no_more_lines_than_glands_and_distinct() -> void:
	for sd: int in [1, 2, 3, 4, 5, 6, 7, 8]:
		var res: JunctionLayout.Result = _layout(sd, 6 + sd * 3)
		for j: NetworkJunction in res.record.junctions:
			expect(j.line_ids.size() <= GlandTable.count(j.size), "seed %d junction %d has %d lines" % [sd, j.id, j.line_ids.size()])
			expect_eq(j.gland_ids.size(), j.line_ids.size())
			var seen: Dictionary = {}
			for g: int in j.gland_ids:
				expect(g >= 0 and g < GlandTable.count(j.size), "gland %d out of range" % g)
				expect(not seen.has(g), "seed %d junction %d reuses gland %d" % [sd, j.id, g])
				seen[g] = true
			var up: int = JunctionLayout._upstream_index(res, j)
			if not j.line_ids.is_empty():
				expect_eq(j.gland_ids[up], 0, "feed gland holds the upstream line")


func test_each_line_takes_nearest_free_gland_and_facing_points_feed_at_upstream() -> void:
	var res: JunctionLayout.Result = JunctionLayout.Result.new()
	var t: NetworkJunction = NetworkJunction.new()
	t.id = 0
	t.size = NetworkJunction.Size.TRUNK
	res.record.junctions.append(t)
	res.hub_id = 1
	var hub: NetworkJunction = NetworkJunction.new()
	hub.id = 1
	hub.size = NetworkJunction.Size.HUB
	hub.position = Vector3(100.0, 0.0, 0.0)
	res.record.junctions.append(hub)
	# Upstream east; others to the north-east, south, and west.
	var others: Array[Vector3] = [Vector3(50, 0, 80), Vector3(0, 0, -100), Vector3(-100, 0, 0)]
	var ids: Array[int] = [1, 2, 3]
	for k: int in range(3):
		var f: NetworkJunction = NetworkJunction.new()
		f.id = 2 + k
		f.position = others[k]
		res.record.junctions.append(f)
	var tos: Array[int] = [1, 2, 3, 4]
	for k: int in range(4):
		var l: NetworkLine = NetworkLine.new()
		l.id = k
		l.from_junction = 0
		l.to_junction = tos[k]
		res.record.lines.append(l)
		t.line_ids.append(k)
		t.breaker_states.append(0)
	JunctionLayout._assign_glands(res, t)
	var tol: float = deg_to_rad(1.0)
	# The feed gland faces upstream, or is turned from it by whole steps up to a quarter turn where that serves the
	# other lines better (on the 9 m trunk vault, #2403, one step does: the side glands stand further out).
	var turn: float = angle_difference(GlandTable.heading_of(t.size, 0) + t.facing, PI / 2.0)
	expect(absf(turn) < PI / 2.0 + tol, "feed gland faces within a quarter turn of upstream (%.1f deg)" % rad_to_deg(turn))
	var steps: float = turn / JunctionLayout.FACING_STEP_RAD
	expect(absf(steps - roundf(steps)) * JunctionLayout.FACING_STEP_RAD < tol, "the turn is a whole number of steps")
	expect_eq(t.gland_ids[0], 0)
	# No two leads, drawn out of their glands and on along their lines, cross; and swapping any two lines' glands
	# does not make the leads shorter in all.
	var lead: Callable = func(k: int, g: int) -> Array:
		var start: Array = JunctionLayout._lead_start(t, g)
		var h: float = _line_heading(res, t, t.line_ids[k])
		return [start[0], start[1], Vector2(sin(h), cos(h)) * JunctionLayout.LEAD_REACH_M]
	var length: Callable = func(p: Array) -> float:
		return (p[1] as Vector2).distance_to(p[0]) + (p[2] as Vector2).distance_to(p[1])
	for a: int in range(4):
		for b: int in range(a + 1, 4):
			var la: Array = lead.call(a, t.gland_ids[a])
			var lb: Array = lead.call(b, t.gland_ids[b])
			expect(not JunctionLayout._leads_cross(la, lb), "leads of lines %d and %d cross" % [a, b])
			if a > 0:
				var now: float = length.call(la) + length.call(lb)
				var swapped: float = length.call(lead.call(a, t.gland_ids[b])) + length.call(lead.call(b, t.gland_ids[a]))
				expect(now <= swapped + 0.0001, "lines %d and %d are shorter swapped" % [a, b])
	var seen: Dictionary = {}
	for g: int in t.gland_ids:
		expect(not seen.has(g))
		seen[g] = true


func test_gland_table_matches_scenes() -> void:
	for size: int in range(SCENES.size()):
		var packed: PackedScene = load(SCENES[size]) as PackedScene
		expect(packed != null, "scene loads: %s" % SCENES[size])
		if packed == null:
			continue
		var root: Node = packed.instantiate()
		expect_eq(GlandTable.NAMES[size].size(), GlandTable.count(size))
		for g: int in range(GlandTable.count(size)):
			var node: Node3D = root.get_node_or_null(NodePath(GlandTable.NAMES[size][g])) as Node3D
			expect(node != null, "%s has %s" % [SCENES[size], GlandTable.NAMES[size][g]])
			if node != null:
				expect(node.position.distance_to(GlandTable.position_of(size, g)) < 0.01, "%s %s moved" % [SCENES[size], node.name])
				# Turned square to its wall (+Z out along the wall's normal), the routing's gland axis.
				expect(absf(angle_difference(node.rotation.y, GlandTable.axis_of(size, g))) < 0.01,
						"%s %s faces square out of its wall" % [SCENES[size], node.name])
		var glands: int = 0
		for c: Node in root.get_children():
			if String(c.name).begins_with("Gland_"):
				glands += 1
		expect_eq(glands, GlandTable.count(size), "no extra glands in %s" % SCENES[size])
		root.free()


const GLAND_SCENES: Array[String] = [
	"res://assets/models/facility_parts/cable_gland/cable_gland_field.tscn",
	"res://assets/models/facility_parts/cable_gland/cable_gland_trunk.tscn",
	"res://assets/models/facility_parts/cable_gland/cable_gland_hub.tscn",
	"res://assets/models/facility_parts/cable_gland/cable_gland_hub.tscn",
]


func test_gland_exits_match_the_gland_scenes() -> void:
	for size: int in range(SCENES.size()):
		var root: Node = (load(GLAND_SCENES[size]) as PackedScene).instantiate()
		var cable: Marker3D = root.get_node_or_null(^"Cable") as Marker3D
		expect(cable != null, "%s has a Cable marker" % GLAND_SCENES[size])
		if cable != null:
			var want: Vector3 = Vector3(0.0, GlandTable.EXITS[size].y, GlandTable.EXITS[size].x)
			expect(cable.position.distance_to(want) < 0.002, "%s Cable at %s, table %s" % [GLAND_SCENES[size], cable.position, want])
			expect(GlandTable.exit_height(size) < 0.6, "the cable leaves low")
		root.free()


func test_exit_is_out_along_the_heading_from_the_gland() -> void:
	for size: int in range(SCENES.size()):
		for g: int in range(GlandTable.count(size)):
			var base: Vector3 = GlandTable.position_of(size, g)
			var tip: Vector3 = GlandTable.exit_of(size, g)
			var h: float = GlandTable.axis_of(size, g)
			var out: Vector2 = Vector2(tip.x - base.x, tip.z - base.z)
			expect(absf(out.length() - GlandTable.EXITS[size].x) < 0.0001)
			expect(absf(angle_difference(atan2(out.x, out.y), h)) < 0.0001, "size %d gland %d exits along its axis" % [size, g])
			expect(absf(tip.y - GlandTable.exit_height(size)) < 0.0001)
