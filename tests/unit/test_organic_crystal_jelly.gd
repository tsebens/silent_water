extends TestCase
## The generated crystal jelly: one static GLB, no script, a 20 cm dome bell over long fine tentacles, centred on the origin.

const SCENE: String = "res://assets/models/organics/crystal_jelly/crystal_jelly.tscn"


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
	expect(b.size.x > 0.19 and b.size.x < 0.215, "bell about 20 cm across: %f" % b.size.x)
	expect(b.size.z > 0.19 and b.size.z < 0.215, "round: %f" % b.size.z)
	expect(b.size.y > 0.28 and b.size.y < 0.42, "bell and long tentacles: %f" % b.size.y)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.01, "centred on X")
	expect_near(b.position.y + b.size.y / 2.0, 0.0, 0.01, "centred on Y")
	a.queue_free()


func test_surfaces_named_for_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	for role: String in ["glass", "anemone_tentacle", "indicator_ok"]:
		expect(names.has(role), "%s surface: %s" % [role, names])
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
