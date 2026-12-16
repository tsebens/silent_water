extends TestCase
## The handrail facility part (M38.7, #2496): four named parts, each with its own role, the height and post pitch of
## the reference run, and a box collision that reaches the rail top.

const SCENE: String = "res://assets/models/facility_parts/handrail/handrail.tscn"
const PARTS: Dictionary = {
	"TopRail": "handrail_top",
	"Posts": "handrail_post",
	"IntermediateRails": "handrail_mid",
	"KickPlate": "handrail_kick",
}
const HEIGHT_M: float = 1.0
const RISE_M: float = 1.0
const PITCH_M: float = 1.2
const TRIANGLE_BUDGET: int = 2000


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _bounds(n: Node3D, under: Node) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in under.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func test_each_named_part_exists_with_its_role() -> void:
	var n: Node3D = _make()
	for part: String in PARTS:
		var node: Node = n.get_node_or_null(part)
		expect(node != null, "%s exists" % part)
		if node == null:
			continue
		var found: bool = false
		for m: Node in node.find_children("*", "MeshInstance3D", true, false):
			var mesh: Mesh = (m as MeshInstance3D).mesh
			for s: int in mesh.get_surface_count():
				var mat: Material = mesh.surface_get_material(s)
				expect(mat != null and mat.resource_name == PARTS[part], "%s surface %d has role %s" % [part, s, PARTS[part]])
				found = true
		expect(found, "%s has a mesh" % part)
	n.queue_free()


func test_role_files_exist() -> void:
	for part: String in PARTS:
		expect(ResourceLoader.exists("res://assets/palette/roles/%s.tres" % PARTS[part]), "role %s" % PARTS[part])
	expect(ResourceLoader.exists("res://assets/palette/looks/signal_yellow.tres"), "the signal_yellow look")


func test_rail_height() -> void:
	var n: Node3D = _make()
	var top: AABB = _bounds(n, n.get_node("TopRail"))
	# Tube is 40 mm across and its top is at the stated height: the lowest part of the run (flat) has its underside 40 mm
	# below, and the upper landing is the rise higher.
	expect_near(top.position.y, HEIGHT_M - 0.04, 0.02, "the lowest rail underside: %s" % top)
	expect_near(top.end.y, HEIGHT_M + RISE_M, 0.02, "the highest rail top: %s" % top)
	n.queue_free()


func test_post_pitch_holds() -> void:
	var n: Node3D = _make()
	var bases: PackedVector3Array = n.get_meta("post_bases_m") as PackedVector3Array
	expect_near(float(n.get_meta("post_pitch_m")), PITCH_M, 0.0001, "the pitch is written on the scene")
	expect(bases.size() >= 6, "at least six posts: %d" % bases.size())
	# Order along the run, which goes +X then +Z.
	var sorted: Array[Vector3] = []
	sorted.assign(bases)
	sorted.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x + a.z < b.x + b.z)
	for i: int in range(sorted.size() - 1):
		var gap: float = sorted[i].distance_to(sorted[i + 1])
		expect(gap <= PITCH_M + 0.001, "post gap %d is %.3f m, over the pitch %.1f m" % [i, gap, PITCH_M])
	# Every recorded base has a flange in the Posts mesh: a vertex within the flange radius (40 mm), at the foot.
	var verts: PackedVector3Array = PackedVector3Array()
	for m: Node in n.get_node("Posts").find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var to_root: Transform3D = n.global_transform.affine_inverse() * mi.global_transform
		for s: int in mi.mesh.get_surface_count():
			for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
				verts.append(to_root * v)
	for b: Vector3 in bases:
		var near: bool = false
		for v: Vector3 in verts:
			if v.distance_to(b) < 0.045:
				near = true
				break
		expect(near, "a post foot at %s" % b)
	n.queue_free()


func test_collision_stops_a_fall_and_has_no_catches() -> void:
	var n: Node3D = _make()
	var body: StaticBody3D = n.get_node("Collision") as StaticBody3D
	expect(body != null, "a Collision body")
	var boxes: int = 0
	for c: Node in body.get_children():
		var cs: CollisionShape3D = c as CollisionShape3D
		var box: BoxShape3D = cs.shape as BoxShape3D
		expect(box != null, "%s is a box" % c.name)
		boxes += 1
		var top: float = cs.transform.origin.y + box.size.y / 2.0
		expect(top >= HEIGHT_M - 0.01, "%s reaches the rail top: %.3f" % [c.name, top])
		expect(box.size.z >= 0.04, "%s is not thinner than a tube" % c.name)
	expect(boxes >= 4, "a box per straight run: %d" % boxes)
	n.queue_free()


func test_triangles_are_under_budget() -> void:
	var n: Node3D = _make()
	var total: int = 0
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (m as MeshInstance3D).mesh
		for s: int in mesh.get_surface_count():
			total += (mesh.surface_get_array_len(s) if mesh.surface_get_array_index_len(s) == 0 else mesh.surface_get_array_index_len(s)) / 3
	expect(total > 0 and total <= TRIANGLE_BUDGET, "%d triangles" % total)
	n.queue_free()
