extends TestCase
## CreatureBudget: the nearest N spawners stay active, the rest are parked, moving the focus re-ranks, 0 means no limit.


func _line(n: int) -> PackedVector3Array:
	var p: PackedVector3Array = PackedVector3Array()
	for i: int in range(n):
		p.append(Vector3(float(i) * 10.0, 0.0, 0.0))
	return p


func _active(mask: PackedByteArray) -> Array[int]:
	var r: Array[int] = []
	for i: int in range(mask.size()):
		if mask[i] == 1:
			r.append(i)
	return r


func test_nearest_n_are_active() -> void:
	var a: Array[int] = _active(CreatureBudget.active_mask(_line(6), Vector3.ZERO, 3))
	expect_eq(a, [0, 1, 2] as Array[int])


func test_moving_focus_reranks() -> void:
	var a: Array[int] = _active(CreatureBudget.active_mask(_line(6), Vector3(50.0, 0.0, 0.0), 2))
	expect_eq(a, [4, 5] as Array[int])
	expect(not a.has(0), "the old nearest is parked")


func test_zero_or_negative_cap_is_unlimited() -> void:
	expect_eq(_active(CreatureBudget.active_mask(_line(5), Vector3.ZERO, 0)).size(), 5)
	expect_eq(_active(CreatureBudget.active_mask(_line(5), Vector3.ZERO, -1)).size(), 5)


func test_cap_above_count_keeps_all() -> void:
	expect_eq(_active(CreatureBudget.active_mask(_line(3), Vector3.ZERO, 10)).size(), 3)


func test_apply_parks_nodes() -> void:
	var nodes: Array[Node3D] = []
	for i: int in range(4):
		var n: Node3D = Node3D.new()
		n.position = Vector3(float(i) * 10.0, 0.0, 0.0)
		nodes.append(n)
	expect_eq(CreatureBudget.apply(nodes, Vector3.ZERO, 2), 2)
	expect(not CreatureBudget.is_parked(nodes[0]) and nodes[0].visible, "nearest active")
	expect(CreatureBudget.is_parked(nodes[3]) and not nodes[3].visible, "far parked")
	expect_eq(CreatureBudget.apply(nodes, Vector3(30.0, 0.0, 0.0), 2), 2)
	expect(CreatureBudget.is_parked(nodes[0]), "re-ranked: old nearest parked")
	expect(not CreatureBudget.is_parked(nodes[3]), "re-ranked: new nearest woken")
	expect_eq(CreatureBudget.apply(nodes, Vector3.ZERO, 0), 4)
	expect(not CreatureBudget.is_parked(nodes[3]), "no limit wakes all")
	for n: Node3D in nodes:
		n.free()
