extends TestCase
## The squid scene: a static smooth-shaded squid, no script, about 0.5 m long, arms toward +Z.

const SCENE: String = "res://assets/models/organics/squid/squid.tscn"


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
	expect(ps != null, "squid scene loads")
	var f: Node3D = ps.instantiate() as Node3D
	runner.add_child(f)
	expect(f.get_script() == null, "root has no script")
	f.queue_free()


func test_length_and_centring() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var b: AABB = _body_box(f)
	expect(b.size.z > 0.475 and b.size.z < 0.525, "about 0.5 m long: %f" % b.size.z)
	expect(b.size.z > 2.0 * b.size.y, "much longer than tall: %f" % b.size.y)
	expect(b.size.z > 2.0 * b.size.x, "much longer than wide: %f" % b.size.x)
	expect_near(b.get_center().x, 0.0, 0.01, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.01, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.01, "centred in Z")
	f.queue_free()


func test_mantle_is_back_and_limbs_are_front() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var fwd: AABB = AABB()
	var fwd_first: bool = true
	var back_w: float = 0.0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.15:
					fwd = AABB(p, Vector3.ZERO) if fwd_first else fwd.expand(p)
					fwd_first = false
				if p.z < -0.1:
					back_w = maxf(back_w, absf(p.x))
	expect(not fwd_first and fwd.size.x < 0.1, "thin arms and tentacles at the front (%s)" % fwd.size)
	expect(back_w > 0.08, "the tail fins spread the rear (%f)" % back_w)
	f.queue_free()
