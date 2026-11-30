extends TestCase
## The generated giant isopod: one static GLB, no script, about 0.30 m long, on Y=0, head toward +Z, two palette roles.

const SCENE: String = "res://assets/models/organics/giant_isopod/giant_isopod.tscn"


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func test_root_is_node3d_without_script() -> void:
	var a: Node3D = _make()
	expect(a.get_script() == null, "the root carries no script")
	expect(not _meshes(a).is_empty(), "a mesh exists")
	a.queue_free()


func test_bounds_and_floor() -> void:
	var a: Node3D = _make()
	var m: MeshInstance3D = _meshes(a)[0]
	var b: AABB = (a.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
	expect(b.size.z > 0.285 and b.size.z < 0.315, "about 0.30 m long: %f" % b.size.z)
	expect(b.size.x > 0.10 and b.size.x < 0.20, "a broad body: %f" % b.size.x)
	expect_near(b.position.y, 0.0, 5e-4, "feet on Y=0")
	expect_near(b.position.x + b.end.x, 0.0, 1e-3, "centred on X")
	expect_near(b.position.z + b.end.z, 0.0, 0.01, "centred on Z")
	a.queue_free()


func test_surfaces_named_for_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	expect_eq(mesh.get_surface_count(), 2)
	for role: String in ["creature_isopod_shell", "creature_isopod_eye"]:
		expect(names.has(role), "%s surface: %s" % [role, names])
	a.queue_free()
