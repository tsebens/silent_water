extends TestCase
## The cauliflower jelly scene: a static bell about 40 cm across, centred on X/Z, no script.

const SCENE: String = "res://assets/models/organics/cauliflower_jelly/cauliflower_jelly.tscn"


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


func test_bounds_match_the_stated_size() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.x > 0.38 and b.size.x < 0.44, "about 40 cm in X: %f" % b.size.x)
	expect(b.size.z > 0.38 and b.size.z < 0.44, "about 40 cm in Z: %f" % b.size.z)
	expect(b.size.y > 0.3 and b.size.y < 0.7, "bell, arms and filaments: %f tall" % b.size.y)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.005, "centred in X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.005, "centred in Z")
	s.queue_free()
