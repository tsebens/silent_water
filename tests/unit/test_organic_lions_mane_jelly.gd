extends TestCase
## The generated lion's mane jelly: one static GLB, no script, bell about 1 m across, about 5 m long, centred on the origin.

const SCENE: String = "res://assets/models/organics/lions_mane_jelly/lions_mane_jelly.tscn"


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


func test_bounds_match_the_stated_size_and_are_centred() -> void:
	var a: Node3D = _make()
	var m: MeshInstance3D = _meshes(a)[0]
	var b: AABB = a.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
	expect(b.size.x > 0.9 and b.size.x < 1.1, "about 1 m across: %f" % b.size.x)
	expect(b.size.z > 0.9 and b.size.z < 1.1, "about 1 m deep: %f" % b.size.z)
	expect(b.size.y > 4.5 and b.size.y < 5.3, "about 5 m long: %f" % b.size.y)
	expect_near(b.position.x + b.size.x / 2.0, 0.0, 0.05, "centred on X")
	expect_near(b.position.y + b.size.y / 2.0, 0.0, 0.05, "centred on Y")
	expect_near(b.position.z + b.size.z / 2.0, 0.0, 0.05, "centred on Z")
	a.queue_free()


func test_surfaces_named_for_roles() -> void:
	var a: Node3D = _make()
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		var mat: Material = mesh.surface_get_material(i)
		names.append(mat.resource_name if mat != null else "")
	expect(names.has("fish_orange"), "bell role surface: %s" % [names])
	expect(names.has("organic_ochre"), "frill and tentacle role surface: %s" % [names])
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
