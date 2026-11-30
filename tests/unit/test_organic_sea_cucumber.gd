extends TestCase
## The sea cucumber scene: a static soft body about 30 cm long, underside on Y=0, tentacle end toward +Z.

const SCENE: String = "res://assets/models/organics/sea_cucumber/sea_cucumber.tscn"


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


func test_scene_loads_with_no_script() -> void:
	var s: Node3D = _make()
	expect(s != null, "scene loads")
	expect(s.get_script() == null, "no script on the root")
	for n: Node in s.find_children("*", "", true, false):
		expect(n.get_script() == null, "no script on %s" % n.name)
	s.queue_free()


func test_about_30_cm_long() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.z > 0.275 and b.size.z < 0.325, "about 30 cm long: %f" % b.size.z)
	expect(b.size.x < b.size.z * 0.5, "narrower than it is long: %f" % b.size.x)
	expect(b.size.y < b.size.z * 0.35, "low profile: %f" % b.size.y)
	s.queue_free()


func test_base_is_on_the_floor() -> void:
	var s: Node3D = _make()
	expect_near(_box(s).position.y, 0.0, 0.001, "lowest point on Y=0")
	s.queue_free()


func test_centred_on_x_and_z() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.005, "centred in X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.025, "centred in Z")
	expect(b.end.z > 0.12, "the tentacle end reaches toward +Z: %f" % b.end.z)
	s.queue_free()
