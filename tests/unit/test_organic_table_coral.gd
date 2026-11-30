extends TestCase
## The table coral scene: a rigid 1.2 m flat plate on a stalk, base on Y=0, centred on X/Z.

const SCENE: String = "res://assets/models/organics/table_coral/table_coral.tscn"


func _box(n: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _make() -> Node3D:
	var s: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(s)
	return s


func test_loads_with_no_script() -> void:
	var s: Node3D = _make()
	expect(s != null, "scene loads")
	for n: Node in [s] + s.find_children("*", "", true, false):
		expect(n.get_script() == null, "no script on %s" % n.name)
	s.queue_free()


func test_about_1_2_m_across_and_a_flat_table() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.x > 1.14 and b.size.x < 1.26, "about 1.2 m in X: %f" % b.size.x)
	expect(b.size.z > 1.14 and b.size.z < 1.26, "about 1.2 m in Z: %f" % b.size.z)
	expect(b.size.y > 0.24 and b.size.y < 0.34, "a short table: %f" % b.size.y)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.01, "centred in X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.01, "centred in Z")
	s.queue_free()


func test_base_on_the_floor() -> void:
	var s: Node3D = _make()
	expect_near(_box(s).position.y, 0.0, 0.001, "lowest point on Y=0")
	s.queue_free()
