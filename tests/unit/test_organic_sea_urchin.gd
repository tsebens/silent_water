extends TestCase
## The sea urchin scene: a rigid 12 cm spined dome, base on Y=0, centred on X/Z.

const SCENE: String = "res://assets/models/organics/sea_urchin/sea_urchin.tscn"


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


func test_about_12_cm_across_and_flattened() -> void:
	var s: Node3D = _make()
	var b: AABB = _box(s)
	expect(b.size.x > 0.11 and b.size.x < 0.13, "about 12 cm in X: %f" % b.size.x)
	expect(b.size.z > 0.11 and b.size.z < 0.13, "about 12 cm in Z: %f" % b.size.z)
	expect(b.size.y > 0.04 and b.size.y < 0.07, "flattened, 4 to 7 cm tall: %f" % b.size.y)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.006, "centred in X")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.006, "centred in Z")
	s.queue_free()


func test_base_on_the_floor() -> void:
	var s: Node3D = _make()
	expect_near(_box(s).position.y, 0.0, 0.001, "lowest point on Y=0")
	s.queue_free()


const ROLES: Array[String] = ["urchin_body"]


func _all_meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


## Every surface's role carries the spiny family (M28.20); every role is used.
func test_every_surface_role_is_spiny() -> void:
	var a: Node3D = _make()
	var used: Dictionary = {}
	for mi: MeshInstance3D in _all_meshes(a):
		for i: int in mi.mesh.get_surface_count():
			var mat: Material = mi.mesh.surface_get_material(i)
			var role: String = mat.resource_name if mat != null else ""
			used[role] = true
			expect(ROLES.has(role), "surface role %s is one of this asset's roles" % role)
	for r: String in ROLES:
		expect(used.has(r), "%s is used" % r)
		var m: WorldRoleMaterial = load("res://assets/palette/roles/%s.tres" % r) as WorldRoleMaterial
		expect(m != null and m.surface != null, "%s has a surface" % r)
		if m == null or m.surface == null:
			continue
		var sf: RoleSurface = m.surface
		expect(sf.detail != null and sf.detail.resource_path.contains("/spiny/"), "%s is the spiny family" % r)
		expect(sf.tiling > 0.0 and sf.tiling <= 1.0, "%s tiling in 0..1" % r)
		expect(sf.detail_strength >= 0.0 and sf.detail_strength <= 1.0, "%s detail strength in 0..1" % r)
		expect(sf.normal_strength >= 0.0 and sf.normal_strength <= 1.0, "%s normal strength in 0..1" % r)
		expect(sf.roughness_strength >= 0.0 and sf.roughness_strength <= 1.0, "%s roughness strength in 0..1" % r)
	a.queue_free()
