extends TestCase
## The glass sponge scene: a rigid 50 cm vase, base on Y=0, centred on X/Z.

const SCENE: String = "res://assets/models/organics/glass_sponge/glass_sponge.tscn"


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


func test_about_50_cm_tall() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.y > 0.47 and b.size.y < 0.53, "about 50 cm tall: %f" % b.size.y)
	expect(b.size.x > 0.2 and b.size.x < 0.32, "a vase 20 to 32 cm across in X: %f" % b.size.x)
	expect(b.size.z > 0.2 and b.size.z < 0.32, "a vase 20 to 32 cm across in Z: %f" % b.size.z)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.02, "centred in X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.02, "centred in Z")
	s.queue_free()


func test_base_on_the_floor() -> void:
	var s: Node3D = _make()
	expect_near(_box(s).position.y, 0.0, 0.004, "lowest point on Y=0")
	s.queue_free()
