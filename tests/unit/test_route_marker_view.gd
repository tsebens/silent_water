extends TestCase
## RouteMarkerView instances the route_marker kit scene, about 1 m tall; default markers sit 50 m apart.


func _bounds(n: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func test_view_marker_is_about_one_metre_tall() -> void:
	var l: NetworkLine = NetworkLine.new()
	l.id = 1
	l.markers = PackedVector3Array([Vector3.ZERO])
	var g: NetworkGraph = NetworkGraph.new(NetworkRecord.new())
	var view: RouteMarkerView = RouteMarkerView.new()
	runner.add_child(view)
	view.bind(g, null, l)
	expect_eq(view.marker_count(), 1)
	var m: Node3D = view.get_child(0) as Node3D
	var h: float = _bounds(m).size.y * m.scale.y
	expect(absf(h - 1.0) < 0.1, "height %f" % h)
	expect(m.get_node_or_null("Lamp") != null, "has a lamp")
	view.queue_free()


func test_default_markers_are_50_m_apart() -> void:
	var t: NetworkTuning = NetworkTuning.new()
	expect_near(t.marker_spacing_m, 50.0)
	var pl: PackedVector3Array = PackedVector3Array([Vector3(0, 0, 0), Vector3(500, 0, 0)])
	var ms: PackedVector3Array = RouteSmoothing.markers(pl, t.marker_spacing_m)
	expect(ms.size() >= 2, "markers %d" % ms.size())
	for i: int in range(1, ms.size()):
		expect_near(ms[i].distance_to(ms[i - 1]), 50.0, 0.01)
