extends TestCase
## The pillar coral scene: a rigid 1.5 m colony, base on Y=0, centred on X/Z.

const SCENE: String = "res://assets/models/organics/pillar_coral/pillar_coral.tscn"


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


func test_about_1_5_m_tall() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.y > 1.4 and b.size.y < 1.6, "about 1.5 m tall: %f" % b.size.y)
	expect(b.size.x > 0.5 and b.size.x < 1.0, "a colony under 1 m across in X: %f" % b.size.x)
	expect(b.size.z > 0.5 and b.size.z < 1.0, "a colony under 1 m across in Z: %f" % b.size.z)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.08, "centred in X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.08, "centred in Z")
	s.queue_free()


func test_base_on_the_floor() -> void:
	var s: Node3D = _make()
	expect_near(_box(s).position.y, 0.0, 0.001, "lowest point on Y=0")
	s.queue_free()
