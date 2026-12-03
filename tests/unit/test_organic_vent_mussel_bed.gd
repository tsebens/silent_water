extends TestCase
## The vent mussel bed scene: a rigid 1 m bed of mussels, base on Y=0, centred on X/Z.

const SCENE: String = "res://assets/models/organics/vent_mussel_bed/vent_mussel_bed.tscn"


func _box(n: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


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


func test_about_1_m_across_and_under_35_cm_tall() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.x > 0.9 and b.size.x < 1.1, "about 1 m in X: %f" % b.size.x)
	expect(b.size.z > 0.9 and b.size.z < 1.1, "about 1 m in Z: %f" % b.size.z)
	expect(b.size.y > 0.15 and b.size.y < 0.35, "a low bed: %f" % b.size.y)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.04, "centred in X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.04, "centred in Z")
	s.queue_free()


func test_base_on_the_floor() -> void:
	var s: Node3D = _make()
	expect_near(_box(s).position.y, 0.0, 0.001, "lowest point on Y=0")
	s.queue_free()


## Every surface's role carries a family surface, except the documented eye roles (a small glossy eye is not a shell).
const EYE_ROLES: Array[String] = []


func test_every_role_has_a_family_surface() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	for i: int in mesh.get_surface_count():
		var mat: WorldRoleMaterial = mesh.surface_get_material(i) as WorldRoleMaterial
		expect(mat != null, "surface %d is a world role material" % i)
		if mat != null and not EYE_ROLES.has(mat.resource_name):
			expect(mat.surface != null, "%s has a family surface" % mat.resource_name)
	a.queue_free()
