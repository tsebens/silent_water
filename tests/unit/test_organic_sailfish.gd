extends TestCase
## The sailfish scene: a static smooth-shaded sailfish, no script, about 2.5 m bill to tail, nose toward +Z.

const SCENE: String = "res://assets/models/organics/sailfish/sailfish.tscn"


func _body_box(root: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var b: AABB = root.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func test_scene_loads_with_no_script() -> void:
	var ps: PackedScene = load(SCENE) as PackedScene
	expect(ps != null, "sailfish scene loads")
	var f: Node3D = ps.instantiate() as Node3D
	runner.add_child(f)
	expect(f.get_script() == null, "root has no script")
	f.queue_free()


func test_length_and_centring() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var b: AABB = _body_box(f)
	expect(b.size.z > 2.375 and b.size.z < 2.625, "about 2.5 m long: %f" % b.size.z)
	expect(b.size.z > 2.0 * b.size.y, "much longer than tall: %f" % b.size.y)
	expect(b.size.y > b.size.x, "the sail makes it taller than wide")
	expect_near(b.get_center().x, 0.0, 0.02, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.02, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.02, "centred in Z")
	f.queue_free()


func test_bill_is_plus_z_and_sail_is_up() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var front: AABB = AABB()
	var front_first: bool = true
	var top_z: float = 0.0
	var top_y: float = -INF
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.9:
					front = AABB(p, Vector3.ZERO) if front_first else front.expand(p)
					front_first = false
				if p.y > top_y:
					top_y = p.y
					top_z = p.z
	expect(not front_first and front.size.x < 0.05 and front.size.y < 0.05, "a thin bill in the front 0.35 m (%s)" % front.size)
	expect(top_y > 0.3, "the sail stands on the back (%f)" % top_y)
	expect(top_z < 0.8 and top_z > -0.6, "the sail is along the middle of the back (%f)" % top_z)
	f.queue_free()
