extends TestCase
## The sensor post facility part: a static scene with the service hatch flush in its pod face and a PodHatch anchor.

const PATH: String = "res://assets/models/facility_parts/sensor_post/sensor_post.tscn"
const TRIANGLE_BUDGET: int = 2000


func _make() -> Node3D:
	var n: Node3D = (load(PATH) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _bounds(n: Node3D, skip: Node) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		if skip != null and skip.is_ancestor_of(m):
			continue
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _triangles(root: Node) -> int:
	var total: int = 0
	for m: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (m as MeshInstance3D).mesh
		for s: int in mesh.get_surface_count():
			total += (mesh.surface_get_array_len(s) if mesh.surface_get_array_index_len(s) == 0 else mesh.surface_get_array_index_len(s)) / 3
	return total


func test_scene_loads_without_a_script() -> void:
	var n: Node3D = _make()
	expect(n != null, "scene loads")
	expect(n.get_script() == null, "no script")
	expect(n.get_node_or_null("Hatch") != null, "the service hatch is instanced")
	n.queue_free()


func test_pod_hatch_anchor_is_on_the_hatch_face() -> void:
	var n: Node3D = _make()
	var a: Node3D = n.get_node_or_null("PodHatch") as Node3D
	expect(a != null, "PodHatch anchor exists")
	if a != null:
		expect(a.position.distance_to(Vector3(0.0, 1.4, 0.9)) < 0.05, "PodHatch at (0, 1.4, 0.9): %s" % a.position)
		var c: Node3D = n.get_node_or_null("Hatch/Centre") as Node3D
		if c != null:
			var centre: Vector3 = n.global_transform.affine_inverse() * c.global_position
			expect(absf(centre.y - 1.4) < 0.001 and absf(centre.z - 0.9) < 0.001, "hatch Centre at y=1.4 on z=0.9: %s" % centre)
	n.queue_free()


func test_post_is_grounded_5m_tall_and_flush() -> void:
	var n: Node3D = _make()
	var box: AABB = _bounds(n, null)
	expect(absf(box.position.y) < 0.001, "grounded at Y=0: %s" % box)
	expect(absf(box.end.y - 5.0) < 0.001, "5.0 m tall: %s" % box)
	expect(absf(box.size.x - 3.0) < 0.001, "foot radius 1.5 m: %s" % box)
	var above: AABB = _bounds(n, n.get_node("Body"))
	expect(above.end.z < 0.9 + 0.001, "hatch does not pass z=0.9: %s" % above)
	n.queue_free()


func test_triangles_are_under_budget() -> void:
	var n: Node3D = _make()
	var t: int = _triangles(n)
	expect(t > 0 and t <= TRIANGLE_BUDGET, "%d triangles, budget %d" % [t, TRIANGLE_BUDGET])
	n.queue_free()
