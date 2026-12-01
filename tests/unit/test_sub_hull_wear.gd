extends TestCase
## The hull's baked wear weight (tools/build_sub_hull.py, docs/palette.md "Wear"): COLOR_0 holds (weight, 0, 0, 0),
## high at the hatch rim and along the walkway, low mid-deck away from it and on the walls.

const HULL: PackedScene = preload("res://assets/sub/sub_hull.glb")

var hull: Node3D


func before_each() -> void:
	hull = HULL.instantiate() as Node3D
	runner.add_child(hull)


func after_each() -> void:
	hull.free()


## Every (vertex, weight) of a part.
func _weights(part_name: String) -> Array[Vector4]:
	var out: Array[Vector4] = []
	var mi: MeshInstance3D = hull.get_node_or_null(part_name) as MeshInstance3D
	if mi == null:
		return out
	var arrays: Array = mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	if cols.size() != verts.size():
		return out
	for i: int in range(verts.size()):
		out.append(Vector4(verts[i].x, verts[i].z, cols[i].r, cols[i].a))
	return out


func test_baked_parts_carry_the_weight_with_alpha_zero() -> void:
	for n: String in ["hull_shell", "deck_midships", "deck_cockpit", "bulkhead", "hatch_frame", "dome_rim", "cockpit_step"]:
		var w: Array[Vector4] = _weights(n)
		expect(not w.is_empty(), "%s has COLOR_0" % n)
		for v: Vector4 in w:
			if v.w > 0.01:
				expect(false, "%s: a vertex without the baked flag (alpha %s)" % [n, v.w])
				break


func test_glass_has_no_weight() -> void:
	expect(_weights("dome_glass").is_empty(), "the glass is not a textured role and carries none")


func test_hatch_rim_is_high() -> void:
	var w: Array[Vector4] = _weights("hatch_frame")
	expect(not w.is_empty(), "hatch frame weights")
	for v: Vector4 in w:
		expect(v.z >= 0.8, "hatch rim weight %.2f" % v.z)
	var lowest: float = 1.0
	var highest: float = 0.0
	for v: Vector4 in _weights("bulkhead"):
		if absf(v.x) <= 0.375 + 0.01:
			highest = maxf(highest, v.z)
		lowest = minf(lowest, v.z)
	expect(highest >= 0.8, "the bulkhead is worn at the hatch opening (%.2f)" % highest)
	expect(lowest <= 0.1, "and not away from it (%.2f)" % lowest)


func test_deck_is_worn_on_the_walkway_not_mid_deck() -> void:
	var walk: float = 0.0
	var side: float = 1.0
	for v: Vector4 in _weights("deck_midships"):
		if absf(v.x) < 0.31:
			walk = maxf(walk, v.z)
		if absf(v.x) > 0.8:
			side = minf(side, v.z)
	expect(walk >= 0.7, "walkway weight %.2f" % walk)
	expect(side <= 0.1, "mid-deck weight away from the walkway %.2f" % side)


func test_walls_are_the_least_worn() -> void:
	for v: Vector4 in _weights("hull_shell"):
		expect(v.z <= 0.1, "wall weight %.2f" % v.z)
		break
