extends TestCase
## The staghorn coral scene: a rigid 80 cm thicket, base on Y=0, centred on X/Z.

const SCENE: String = "res://assets/models/organics/staghorn_coral/staghorn_coral.tscn"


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


func test_about_80_cm_across() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.x > 0.72 and b.size.x < 0.88, "about 80 cm in X: %f" % b.size.x)
	expect(b.size.z > 0.72 and b.size.z < 0.88, "about 80 cm in Z: %f" % b.size.z)
	expect(b.size.y > 0.4 and b.size.y < 0.8, "a bush about as tall as wide: %f" % b.size.y)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.06, "centred in X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.06, "centred in Z")
	s.queue_free()


func test_base_on_the_floor() -> void:
	var s: Node3D = _make()
	expect_near(_box(s).position.y, 0.0, 0.001, "lowest point on Y=0")
	s.queue_free()


func test_surfaces_are_porous_with_polyp_dappling() -> void:
	var s: Node3D = _make()
	var roles: Array[String] = []
	for m: Node in s.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (m as MeshInstance3D).mesh
		for i: int in mesh.get_surface_count():
			var mat: WorldRoleMaterial = mesh.surface_get_material(i) as WorldRoleMaterial
			expect(mat != null, "surface %d has a world role material" % i)
			if mat == null:
				continue
			roles.append(mat.resource_name)
			expect(mat.surface != null, "%s has a surface" % mat.resource_name)
			if mat.surface == null:
				continue
			expect(mat.surface.resource_path.ends_with("/porous.tres"), "%s is porous" % mat.resource_name)
			expect(mat.surface.tiling > 0.0, "%s tiling" % mat.resource_name)
			for v: float in [mat.surface.detail_strength, mat.surface.normal_strength / 2.0, mat.surface.roughness_strength]:
				expect(v >= 0.0 and v <= 1.0, "%s strengths in 0..1" % mat.resource_name)
			if ['staghorn_coral_body', 'staghorn_coral_tip'].has(mat.resource_name):
				expect(mat.pattern != &"", "%s has a pattern swatch" % mat.resource_name)
	for r: String in ['staghorn_coral_body', 'staghorn_coral_tip']:
		expect(roles.has(r), "role %s present: %s" % [r, roles])
	s.queue_free()
