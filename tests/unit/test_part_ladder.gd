extends TestCase
## The ladder facility part (#2382): one scene for every height. Ladder lays a one-rung section out every pitch,
## with brackets, caps and optional rails above, and sizes the collision box and the ClimbTransit.

const SCENE: String = "res://assets/models/facility_parts/ladder/ladder.tscn"
const PITCH: float = 0.3


func _make(rungs: int = 8, rails_above: int = 0) -> Ladder:
	var n: Ladder = (load(SCENE) as PackedScene).instantiate() as Ladder
	n.rungs = rungs
	n.rails_above = rails_above
	runner.add_child(n)
	return n


func _bounds(n: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _parts(n: Ladder, scene: PackedScene) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c: Node in n.get_node(^"Parts").get_children(true):
		if c.scene_file_path == scene.resource_path:
			out.append(c as Node3D)
	return out


func test_scene_carries_the_fixed_spacing() -> void:
	var n: Ladder = _make()
	expect_near(n.rung_pitch_m, PITCH, 0.0001, "rung pitch")
	expect_near(n.first_rung_m, PITCH / 2.0, 0.0001, "the bottom rung is half a pitch up")
	expect_near(n.rung_height(3), 0.15 + 3.0 * PITCH, 0.0001, "rung 3's height")
	expect_near(n.height_m(), 8.0 * PITCH, 0.0001, "8 rungs are 2.4 m")
	expect_eq(Ladder.rungs_for_rise(3.6), 12, "a 3.6 m rise takes 12 rungs")
	expect_eq(Ladder.rungs_for_rise(3.7), 12, "a rise rounds to the nearest pitch")
	expect_eq(Ladder.rungs_for_rise(0.1), 2, "never fewer than two rungs")
	n.queue_free()


func test_sections_stack_at_the_pitch_for_any_height() -> void:
	for rungs: int in [2, 8, 23]:
		var n: Ladder = _make(rungs)
		var sections: Array[Node3D] = _parts(n, n.section_scene)
		expect_eq(sections.size(), rungs, "%d rungs make %d sections" % [rungs, rungs])
		for i: int in sections.size():
			expect_near(sections[i].position.y, float(i) * PITCH, 0.0001, "section %d of %d" % [i, rungs])
		var box: AABB = _bounds(n)
		expect(absf(box.position.z) < 0.001, "%d rungs: the brackets reach the wall at Z=0: %s" % [rungs, box])
		expect(absf(box.get_center().x) < 0.001, "%d rungs: centred on X" % rungs)
		expect(box.size.x <= 0.4 + 0.001 and box.end.z <= 0.35, "%d rungs: within the sub's 0.4 x 0.35 m ladder footprint: %s" % [rungs, box])
		expect(box.position.y > -0.02 and box.end.y < float(rungs) * PITCH + 0.02, "%d rungs: from the foot to the landing, caps included: %s" % [rungs, box])
		n.queue_free()


func test_brackets_at_both_ends_and_every_fourth_rung() -> void:
	var n: Ladder = _make(10)
	var heights: Array[float] = []
	for b: Node3D in _parts(n, n.bracket_scene):
		heights.append(snappedf(b.position.y, 0.001))
	heights.sort()
	var want: Array[float] = [0.15, 1.35, 2.55, 2.85]
	expect_eq(heights.size(), want.size(), "brackets at rungs 0, 4, 8 and 9: %s" % [heights])
	for i: int in mini(heights.size(), want.size()):
		expect_near(heights[i], want[i], 0.001, "bracket %d" % i)
	expect_eq(_parts(n, n.cap_scene).size(), 2, "a cap at each end")
	n.queue_free()


func test_rails_above_the_landing() -> void:
	var n: Ladder = _make(8, 3)
	expect_eq(_parts(n, n.rails_scene).size(), 3, "three rail-only sections")
	expect_near(n.height_m(), 2.4, 0.0001, "the landing stays at the top rung's pitch")
	var box: AABB = _bounds(n)
	expect(box.end.y > 3.3 - 0.001 and box.end.y < 3.3 + 0.02, "the rails end 0.9 m above the landing: %s" % box)
	n.queue_free()


func test_collision_box_covers_the_rails() -> void:
	var n: Ladder = _make(12, 2)
	var shape_node: CollisionShape3D = n.get_node(^"Body/Shape") as CollisionShape3D
	var box: BoxShape3D = shape_node.shape as BoxShape3D
	expect(box != null, "the body has a box")
	if box != null:
		expect_near(box.size.y, 14.0 * PITCH, 0.0001, "as tall as the rails")
		expect_near(shape_node.position.y, 7.0 * PITCH, 0.0001, "centred on them")
		expect_near(box.size.x, 0.4, 0.0001, "as wide as the ladder")
	var other: Ladder = _make(3)
	expect((other.get_node(^"Body/Shape") as CollisionShape3D).shape != box, "each ladder has its own shape")
	other.queue_free()
	n.queue_free()


func test_climb_follows_the_height() -> void:
	var n: Ladder = _make(10)
	var climb: ClimbTransit = n.get_node(^"Climb") as ClimbTransit
	expect(climb != null, "Climb is a ClimbTransit")
	expect_eq(climb.path.size(), 2, "foot and head")
	expect(climb.path[0].is_equal_approx(Vector3(0.0, 0.0, 0.5)), "the foot is on the floor on the climber's line: %s" % climb.path[0])
	expect(climb.path[1].is_equal_approx(Vector3(0.0, 3.0, 0.5)), "the head is at the landing's height: %s" % climb.path[1])
	expect_near(climb.duration, 3.0, 0.0001, "3 m at 1 m/s")
	expect(climb.extra_bounds.has_point(Vector3(0.0, 1.5, 0.5)), "the climb's bounds cover its path")
	expect_eq((climb.get_node(^"Grab") as StaticBody3D).collision_layer, 2, "the grab box is on the interactable layer")
	n.step_off = Vector3(0.0, 0.0, 0.6)
	n.rebuild()
	expect_eq(climb.path.size(), 3, "a step-off adds a third point")
	expect(climb.path[2].is_equal_approx(Vector3(0.0, 3.0, 1.1)), "the step-off is relative to the head: %s" % climb.path[2])
	n.rungs = 40
	n.rebuild()
	expect_near(climb.duration, 4.0, 0.0001, "a long climb is held to ClimbTransit's 4 s")
	n.queue_free()


func test_a_dressing_ladder_cannot_be_climbed() -> void:
	var n: Ladder = _make(6)
	n.climbable = false
	n.rebuild()
	expect_eq((n.get_node(^"Climb/Grab") as StaticBody3D).collision_layer, 0, "no grab box to press E on")
	n.queue_free()


func test_every_surface_wears_a_baked_look() -> void:
	# #2406: grey-painted rails, bare-steel rungs, orange sockets, all fed by each part's baked maps
	var n: Ladder = _make(4, 1)
	var looks: Dictionary = {}
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		for s: int in mi.mesh.get_surface_count():
			var mat: MaterialInstance = mi.get_active_material(s) as MaterialInstance
			expect(mat != null and mat.overrides.has(&"edge_map"), "%s surface %d has a look fed by its baked maps" % [mi.name, s])
			if mat != null and mat.parent != null:
				looks[mat.parent.resource_path.get_file().get_basename()] = true
	for look: String in ["painted_steel", "bare_steel", "orange_paint"]:
		expect(looks.has(look), "a surface wears %s: %s" % [look, looks.keys()])
	n.queue_free()
