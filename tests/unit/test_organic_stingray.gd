extends TestCase
## The stingray scene: a static smooth-shaded stingray, no script, about 80 cm across the wings, front toward +Z.

const SCENE: String = "res://assets/models/organics/stingray/stingray.tscn"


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
	expect(ps != null, "stingray scene loads")
	var f: Node3D = ps.instantiate() as Node3D
	runner.add_child(f)
	expect(f.get_script() == null, "root has no script")
	f.queue_free()


func test_wingspan_and_centring() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var b: AABB = _body_box(f)
	expect(b.size.x > 0.72 and b.size.x < 0.88, "about 80 cm across the wings: %f" % b.size.x)
	expect(b.size.y < 0.24, "flat: %f" % b.size.y)
	expect(b.size.z > b.size.x, "the whip tail makes it longer than wide")
	expect_near(b.get_center().x, 0.0, 0.02, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.02, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.02, "centred in Z")
	f.queue_free()


func test_front_is_plus_z() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	# the wings are in the +Z half, the thin tail in the -Z half
	var wide_front: float = 0.0
	var wide_back: float = 0.0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.0:
					wide_front = maxf(wide_front, absf(p.x))
				elif p.z < -0.35:
					wide_back = maxf(wide_back, absf(p.x))
	expect(wide_front > 0.35, "wings in the front half (%f)" % wide_front)
	expect(wide_back < 0.05, "only the tail behind (%f)" % wide_back)
	f.queue_free()
