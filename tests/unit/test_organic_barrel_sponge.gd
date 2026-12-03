extends TestCase
## The generated barrel sponge: one static GLB, no script, about 1 m tall, base on Y=0.

const SCENE: String = "res://assets/models/organics/barrel_sponge/barrel_sponge.tscn"


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func test_loads_with_no_script_and_one_mesh() -> void:
	var a: Node3D = _make()
	expect(a.get_script() == null, "the root carries no script")
	expect_eq(_meshes(a).size(), 1)
	a.queue_free()


func test_bounds_match_the_stated_size() -> void:
	var a: Node3D = _make()
	var m: MeshInstance3D = _meshes(a)[0]
	var b: AABB = a.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
	expect(b.size.y > 0.94 and b.size.y < 1.06, "about 1 m tall: %f" % b.size.y)
	expect(b.size.x < 1.1 and b.size.z < 1.1, "a squat barrel: %f x %f" % [b.size.x, b.size.z])
	expect_near(b.position.y, 0.0, 0.01, "base on Y=0")
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.06, "centred on X")
	a.queue_free()


func test_surface_named_for_role() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	names.sort()
	expect_eq(names, ["barrel_sponge_base", "barrel_sponge_body"] as Array[String])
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

const POROUS_ROLES: Array[String] = ["barrel_sponge_body", "barrel_sponge_base"]


## Every surface's role wears the porous family with a dapple pattern, on the asset's own role (M28.16).
func test_roles_use_the_porous_family() -> void:
	for r: String in POROUS_ROLES:
		var m: WorldRoleMaterial = load("res://assets/palette/roles/%s.tres" % r) as WorldRoleMaterial
		expect(m != null, "%s loads" % r)
		if m == null:
			continue
		expect(not ["fish_white", "organic_ochre", "organic_jelly_bell"].has(r), "%s is not a shared legacy role" % r)
		var s: RoleSurface = m.surface
		expect(s != null and s.detail != null and s.detail.resource_path.contains("/porous/"), "%s is the porous family" % r)
		expect(m.pattern != &"" and m.pattern_active(), "%s has an active dapple pattern" % r)
