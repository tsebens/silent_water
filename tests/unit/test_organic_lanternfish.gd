extends TestCase
## The lanternfish scene: a static smooth-shaded fish, no script, about 8 cm long, nose toward +Z.

const SCENE: String = "res://assets/models/organics/lanternfish/lanternfish.tscn"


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
	expect(ps != null, "lanternfish scene loads")
	var h: Node3D = ps.instantiate() as Node3D
	runner.add_child(h)
	expect(h.get_script() == null, "root has no script")
	for n: Node in h.find_children("*", "Node", true, false):
		expect(n.get_script() == null, "no script on %s" % n.name)
	h.queue_free()


func test_length_and_centring() -> void:
	var h: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(h)
	var b: AABB = _body_box(h)
	expect(b.size.z > 0.075 and b.size.z < 0.085, "about 8 cm long: %f" % b.size.z)
	expect(b.size.z > b.size.x and b.size.z > b.size.y, "longest along Z")
	expect_near(b.get_center().x, 0.0, 0.002, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.002, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.002, "centred in Z")
	h.queue_free()


func test_nose_toward_plus_z() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	# the tail's fork is tall at the -Z end; the nose end narrows to a point
	var nose_h: float = 0.0
	var tail_h: float = 0.0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.037:
					nose_h = maxf(nose_h, absf(p.y))
				elif p.z < -0.037:
					tail_h = maxf(tail_h, absf(p.y))
	expect(tail_h > 0.0 and nose_h > 0.0, "both ends have geometry")
	expect(tail_h > 0.012, "the tail fork stands tall at -Z (%f)" % tail_h)
	f.queue_free()


func test_several_role_surfaces() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var surfaces: int = 0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		surfaces += (n as MeshInstance3D).mesh.get_surface_count()
	expect(surfaces >= 4, "body, fin, eye and light-spot role surfaces: %d" % surfaces)
	f.queue_free()
