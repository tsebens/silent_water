extends TestCase
## The generated hermit crab: a static GLB (no script, no skeleton), about 10 cm long, centred on X/Z, legs on Y=0, front toward +Z, palette roles only, within the 8,000 triangle budget.

const PATH: String = "res://assets/models/organics/hermit_crab/hermit_crab.tscn"
const ROLES: Array[String] = ["creature_bone", "creature_shell", "octopus_eye"]


func _make() -> Node3D:
	var n: Node3D = (load(PATH) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func test_bounds_match_the_size_and_frame() -> void:
	var a: Node3D = _make()
	expect(a.get_script() == null, "no script")
	var ms: Array[MeshInstance3D] = _meshes(a)
	expect_eq(ms.size(), 1)
	var b: AABB = a.global_transform.affine_inverse() * ms[0].global_transform * ms[0].get_aabb()
	expect_near(b.position.y, 0.0, 1e-3, "legs on Y=0")
	expect_near(b.size.z, 0.1, 0.01, "about 10 cm long")
	expect(b.size.y < 0.11 and b.size.x < 0.13, "in proportion: %s" % b.size)
	expect_near(b.position.x + b.end.x, 0.0, 0.005, "centred on X")
	expect_near(b.position.z + b.end.z, 0.0, 0.005, "centred on Z")
	a.queue_free()


func test_surfaces_are_palette_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		names.append(mesh.surface_get_material(i).resource_name)
	for role: String in ROLES:
		expect(names.has(role), "%s surface: %s" % [role, names])
	for n: String in names:
		expect(ROLES.has(n), "known role: %s" % n)
	a.queue_free()


func test_triangle_count_in_budget() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var tris: int = 0
	for i: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(i)
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
		tris += (idx.size() if idx.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	expect(tris > 0 and tris <= 8000, "triangles within budget: %d" % tris)
	a.queue_free()
