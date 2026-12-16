extends TestCase
## The scout's model (#2439, #2440, #2441): a glass dome, a hollow hull with a lining, and bulkheads that carry the
## library's capsule hatches. tools/template_fit/interior.py builds it from interior.json beside the scene.

const SCENE: String = "res://assets/models/vehicles/scout_template/scout_template.tscn"
const SPEC: String = "res://assets/models/vehicles/scout_template/interior.json"
const HATCH: String = "res://assets/models/panels/capsule_wall_hatch/capsule_wall_hatch_left.tscn"
const SOLID_LENGTH: float = 6.73  # the solid model, bow of the dome to the hull's stern (m), before interior.json's scale


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _spec() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(SPEC)) as Dictionary


## The dome's centre and radius in the built model: interior.json gives them in the solid model's metres.
func _dome() -> Array:
	var spec: Dictionary = _spec()
	var k: float = float(spec["scale"])
	var d: Dictionary = spec["dome"]
	return [Vector3(0.0, float(d["centre_y"]), float(d["centre_z"])) * k, float(d["radius"]) * k]


func _mesh(n: Node3D, path: NodePath) -> MeshInstance3D:
	return n.get_node_or_null(path) as MeshInstance3D


func test_the_dome_is_glass_with_two_faces() -> void:
	var n: Node3D = _make()
	var glass: MeshInstance3D = _mesh(n, ^"Model/dome__Glass")
	expect(glass != null, "the dome's glass is there")
	var mat: RoleMaterial = glass.get_surface_override_material(0) as RoleMaterial
	expect(mat != null, "the glass is on a palette role")
	expect_eq(mat.resource_path, "res://assets/palette/roles/glass.tres", "the glass role")
	expect(mat.opacity < 1.0, "glass is see-through")
	var centre: Vector3 = _dome()[0]
	var radius: float = _dome()[1]
	var inner: int = 0
	var outer: int = 0
	var verts: PackedVector3Array = glass.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for v: Vector3 in verts:
		var r: float = v.distance_to(centre)
		if r > radius - 0.02:
			outer += 1
		elif r < radius - 0.05:
			inner += 1
	expect(outer > 50, "the glass has an outer face")
	expect(inner > 50, "the glass has an inner face, a wall thickness in")


func test_the_hull_is_open_behind_the_dome() -> void:
	var n: Node3D = _make()
	var hull: MeshInstance3D = _mesh(n, ^"Model/hull__Hull")
	var verts: PackedVector3Array = hull.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = hull.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var centre: Vector3 = _dome()[0]
	var blocked: int = 0
	for i: int in range(0, idx.size(), 3):
		var c: Vector3 = (verts[idx[i]] + verts[idx[i + 1]] + verts[idx[i + 2]]) / 3.0
		# The solid hull had a flat wall on the plane through the dome's centre, inside the window.
		if absf(c.z - centre.z) < 0.01 and Vector2(c.x, c.y - centre.y).length() < 0.8:
			blocked += 1
	expect_eq(blocked, 0, "no hull face stands between the dome and the cabin")


func test_the_lining_sits_a_wall_thickness_inside_the_hull() -> void:
	var n: Node3D = _make()
	var lining: MeshInstance3D = _mesh(n, ^"Interior/Model/Lining")
	expect(lining != null, "the lining is there")
	var hull: AABB = _mesh(n, ^"Model/hull__Hull").get_aabb()
	for part: String in _spec()["shell_parts"]:  # solids that count as hull: the cabin runs into them
		hull = hull.merge(_mesh(n, NodePath("Model/%s" % part)).get_aabb())
	var box: AABB = lining.get_aabb()
	var wall: float = float(_spec()["wall_m"])
	expect(hull.grow(-wall * 0.5).encloses(AABB(box.position + Vector3(0, 0, 1.2), box.size - Vector3(0, 0, 1.2))),
		"the lining is inside the hull, behind the dome")
	expect(box.size.x > hull.size.x - 4.0 * wall, "the lining is nearly as wide as the hull")
	expect(box.size.z > 6.0, "the lining runs the length of the hull")
	expect(lining.get_surface_override_material(0) != null, "the lining has a role material")


func test_every_bulkhead_and_hatch_in_the_spec_is_built() -> void:
	var n: Node3D = _make()
	var spec: Dictionary = _spec()
	var thick: float = float(spec["bulkhead_m"])
	var levels: Dictionary = spec["levels_m"]
	var hatches: int = 0
	for b: Dictionary in spec["bulkheads"]:
		var slab: MeshInstance3D = _mesh(n, NodePath("Interior/Model/Bulkhead_%s" % b["name"]))
		expect(slab != null, "bulkhead %s is there" % b["name"])
		if slab == null:
			continue
		var box: AABB = slab.get_aabb()
		expect_near(box.get_center().z, float(b["z"]), 0.001, "bulkhead %s stands at its station" % b["name"])
		expect_near(box.size.z, thick, 0.001, "bulkhead %s thickness" % b["name"])
		for h: Dictionary in b["hatches"]:
			hatches += 1
			var node: HingedHatch = n.get_node_or_null(NodePath("Interior/hatch_%s_%s" % [b["name"], h["level"]])) as HingedHatch
			expect(node != null, "the %s hatch on bulkhead %s is a library hatch" % [h["level"], b["name"]])
			if node == null:
				continue
			expect([HATCH, HATCH.replace("_left", "_right")].has(node.scene_file_path), "it is the capsule wall hatch, hinged either side")
			# The opening's centre: 0.25 m sill and half the 1.2 m opening above the deck, on the operator's face.
			expect_near(node.position.y, float(levels[h["level"]]) + 0.85, 0.001, "hatch height")
			var face: float = float(b["z"]) + (thick / 2.0 if h["operator"] == "aft" else -thick / 2.0)
			expect_near(node.position.z, face, 0.001, "the hatch is on the bulkhead's face")
			expect_near(node.basis.z.z, 1.0 if h["operator"] == "aft" else -1.0, 0.001, "the hatch faces its operator")
	expect(hatches > 0, "the spec has hatches")


func test_the_model_is_scaled_for_two_standing_decks() -> void:
	var n: Node3D = _make()
	var spec: Dictionary = _spec()
	var k: float = float(spec["scale"])
	var hull: AABB = _mesh(n, ^"Model/hull__Hull").get_aabb()
	var glass: AABB = _mesh(n, ^"Model/dome__Glass").get_aabb()
	expect_near(hull.end.z - glass.position.z, SOLID_LENGTH * k, 0.02, "the whole model carries the scale")
	# Two decks: the player's 1.75 m under the slab, and under the roof hatch's trunk, the lowest ceiling.
	var levels: Dictionary = spec["levels_m"]
	var lining: AABB = _mesh(n, ^"Interior/Model/Lining").get_aabb()
	expect(float(levels["upper"]) - 0.1 - float(levels["lower"]) >= 1.75, "the lower deck has standing headroom")
	expect(lining.end.y - float(levels["upper"]) >= 1.75, "the upper deck has standing headroom")


func _station(spec: Dictionary, bulkhead: String) -> float:
	for b: Dictionary in spec["bulkheads"]:
		if b["name"] == bulkhead:
			return float(b["z"])
	return NAN


## How many of a mesh's triangles have their centre inside a box in plan (x from x0 to x1, z from z0 to z1).
func _triangles_over(mi: MeshInstance3D, x0: float, x1: float, z0: float, z1: float) -> int:
	var verts: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var count: int = 0
	for i: int in range(0, idx.size(), 3):
		var c: Vector3 = (verts[idx[i]] + verts[idx[i + 1]] + verts[idx[i + 2]]) / 3.0
		if c.x > x0 and c.x < x1 and c.z > z0 and c.z < z1:
			count += 1
	return count


## The shaft in plan: [centre x, centre z, radius of its round ends, half the length of its flat sides].
func _shaft(spec: Dictionary) -> Array[float]:
	var shaft: Dictionary = spec["shaft"]
	var z0: float = _station(spec, shaft["fore"]) + float(spec["bulkhead_m"]) / 2.0
	var z1: float = _station(spec, shaft["aft"]) - float(spec["bulkhead_m"]) / 2.0
	return [float(shaft["centre_x"]), (z0 + z1) / 2.0, (z1 - z0) / 2.0, float(shaft["flat_m"]) / 2.0]


func test_the_interior_wears_the_worn_look_with_its_own_baked_maps() -> void:
	var n: Node3D = _make()
	var model: Node = n.get_node(^"Interior/Model")
	var seen: int = 0
	for child: Node in model.get_children():
		var mi: MeshInstance3D = child as MeshInstance3D
		if mi == null:
			continue
		seen += 1
		var mat: MaterialInstance = mi.get_surface_override_material(0) as MaterialInstance
		expect(mat != null, "%s has a material instance" % mi.name)
		if mat == null:
			continue
		expect_eq(mat.parent.resource_path, "res://assets/palette/looks/painted_steel.tres", "%s inherits the worn look" % mi.name)
		expect(mat.overrides.get(&"ao_map") is Texture2D, "%s has a baked occlusion map" % mi.name)
		expect(mat.overrides.get(&"edge_map") is Texture2D, "%s has a baked edge map" % mi.name)
		var arrays: Array = mi.mesh.surface_get_arrays(0)
		expect(arrays[Mesh.ARRAY_TANGENT] != null and (arrays[Mesh.ARRAY_TANGENT] as PackedFloat32Array).size() > 0, "%s has tangents" % mi.name)
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var inside: bool = true
		for uv: Vector2 in uvs:
			if uv.x < -0.001 or uv.x > 1.001 or uv.y < -0.001 or uv.y > 1.001:
				inside = false
		expect(inside, "%s is unwrapped into the map's square" % mi.name)
	expect(seen >= 8, "the lining, seal, bulkheads, decks and shaft walls are all there")


func test_each_deck_is_at_its_level_and_only_the_lowest_floors_the_shaft() -> void:
	var n: Node3D = _make()
	var spec: Dictionary = _spec()
	var levels: Dictionary = spec["levels_m"]
	for d: Dictionary in spec["decks"]:
		var deck: MeshInstance3D = _mesh(n, NodePath("Interior/Model/Deck_%s" % d["level"]))
		expect(deck != null, "the %s deck is there" % d["level"])
		if deck != null:
			expect_near(deck.get_aabb().end.y, float(levels[d["level"]]), 0.001, "the %s deck's walking surface" % d["level"])
	var sh: Array[float] = _shaft(spec)
	var reach: float = sh[2] * 0.6  # a box well inside the capsule
	var upper: MeshInstance3D = _mesh(n, ^"Interior/Model/Deck_upper")
	var lower: MeshInstance3D = _mesh(n, ^"Interior/Model/Deck_lower")
	expect_eq(_triangles_over(upper, sh[0] - reach, sh[0] + reach, sh[1] - reach, sh[1] + reach), 0, "the shaft has no upper deck")
	expect(_triangles_over(lower, sh[0] - sh[2], sh[0] + sh[2], sh[1] - sh[2], sh[1] + sh[2]) > 0, "the lower deck is the shaft's floor")


func test_the_shaft_has_one_ladder_and_its_hatch_frames_on_the_flat_sides() -> void:
	var n: Node3D = _make()
	var spec: Dictionary = _spec()
	var levels: Dictionary = spec["levels_m"]
	var sh: Array[float] = _shaft(spec)
	var wall: float = float(spec["shaft"]["wall_m"])
	var flat_wall: bool = spec["shaft"].get("shape", "capsule") == "flat_wall"
	# The ladder is on the port wall. A flat-wall shaft has it the climber's reach from centre_x, and its far wall
	# clears the wide side of a hatch frame; a capsule's ends are round about the ends of its flat sides.
	var corner: float = float(spec["shaft"].get("corner_m", 0.10))
	var near: float = sh[0] - 0.5
	var far: float = sh[0] + 0.51 + 0.02 + corner
	for side: Array in [["port", -1.0], ["starboard", 1.0]]:
		var w: MeshInstance3D = _mesh(n, NodePath("Interior/Model/ShaftWall_%s" % side[0]))
		expect(w != null, "the shaft's %s wall is there" % side[0])
		if w == null:
			continue
		var centre: Vector2 = Vector2(sh[0] + float(side[1]) * sh[3], sh[1])
		var face: float = near if float(side[1]) < 0.0 else far
		var off: int = 0
		var verts: PackedVector3Array = w.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for v: Vector3 in verts:
			if flat_wall:
				var out: float = (v.x - face) * float(side[1])     # how far beyond the wall's inner face
				if out < -corner - 0.01 or out > wall + 0.01:
					off += 1
			else:
				var d: float = Vector2(v.x, v.z).distance_to(centre)
				if d < sh[2] - 0.01 or d > sh[2] + wall + 0.01:
					off += 1
		expect_eq(off, 0, "the %s wall has the shaft's shape" % side[0])
		expect(w.get_aabb().size.y > 3.6, "the %s wall runs the shaft's height" % side[0])
	# One ladder, on the port wall, from the lower deck to the roof.
	var ladder: Ladder = n.get_node_or_null(^"Interior/ladder_shaft") as Ladder
	expect(ladder != null, "the shaft's ladder is the library ladder")
	if ladder == null:
		return
	expect_near(ladder.basis.z.x, 1.0, 0.001, "the ladder stands out from the port end")
	expect_near(ladder.position.z, sh[1], 0.001, "midway between the bulkheads")
	expect_near(ladder.position.y, float(levels["lower"]), 0.001, "its foot is on the lower deck")
	var roof: float = _mesh(n, ^"Interior/Model/Lining").get_aabb().end.y
	expect(ladder.position.y + ladder.height_m() > float(levels["upper"]) + 1.5, "it runs past the upper hatches")
	expect(ladder.position.y + ladder.height_m() < roof, "and stops under the roof")
	# Each rail's bracket meets the wall: a flat wall is at the ladder's own plane, a round one is (radius) from the
	# end's centre at the rail.
	if flat_wall:
		expect_near(ladder.position.x, near, 0.002, "the ladder is on the flat wall")
	else:
		var rail: Vector2 = Vector2(ladder.position.x, sh[1] + ladder.body_size_m.x / 2.0)
		expect_near(rail.distance_to(Vector2(sh[0] - sh[3], sh[1])), sh[2], 0.002, "the ladder's rails reach the wall")
	# The shaft's hatches are worked from the ladder. Each one's whole frame is on the flat side (the frame reaches
	# 0.38 m toward the ladder and 0.51 m away from it). In a flat-wall shaft the hatch is on the climber's line; in
	# a capsule it is within arm's reach of it.
	var flat_lo: float = near + corner if flat_wall else sh[0] - sh[3]
	var flat_hi: float = far - corner if flat_wall else sh[0] + sh[3]
	var line: float = ladder.position.x + ladder.climb_line_m
	for b: Dictionary in spec["bulkheads"]:
		if b["name"] != spec["shaft"]["fore"] and b["name"] != spec["shaft"]["aft"]:
			continue
		for h: Dictionary in b["hatches"]:
			var hatch: Node3D = n.get_node(NodePath("Interior/hatch_%s_%s" % [b["name"], h["level"]])) as Node3D
			var what: String = "the %s %s hatch" % [b["name"], h["level"]]
			var frame: AABB = hatch.transform * (hatch.get_node(^"Frame").get_child(0) as MeshInstance3D).get_aabb()
			expect(frame.position.x >= flat_lo - 0.001, "%s's frame is on the flat, ladder side" % what)
			expect(frame.end.x <= flat_hi + 0.001, "%s's frame is on the flat, far side" % what)
			expect(absf(hatch.position.x - line) < (0.001 if flat_wall else 0.45), "%s is on or beside the climber's line" % what)
