extends TestCase
## The shark scene: a static smooth-shaded shark, no script, about 1.8 m long, nose toward +Z.

const SCENE: String = "res://assets/models/organics/shark/shark.tscn"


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
	expect(ps != null, "shark scene loads")
	var f: Node3D = ps.instantiate() as Node3D
	runner.add_child(f)
	expect(f.get_script() == null, "root has no script")
	f.queue_free()


func test_length_and_centring() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var b: AABB = _body_box(f)
	expect(b.size.z > 1.7 and b.size.z < 1.9, "about 1.8 m long: %f" % b.size.z)
	expect(b.size.z > b.size.x and b.size.z > b.size.y, "longest along Z")
	expect_near(b.get_center().x, 0.0, 0.02, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.02, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.02, "centred in Z")
	f.queue_free()


func test_nose_toward_plus_z() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	# the dorsal fin and tail make the tail half taller than the slim nose half
	var tall_front: float = 0.0
	var tall_back: float = 0.0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.45:
					tall_front = maxf(tall_front, absf(p.y))
				elif p.z < -0.45:
					tall_back = maxf(tall_back, absf(p.y))
	expect(tall_back > tall_front, "the tail half (-Z) is taller than the nose half (%f vs %f)" % [tall_back, tall_front])
	f.queue_free()
