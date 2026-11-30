extends TestCase
## The generated giant kelp: static GLBs, no script, three heights (8, 14 default, 20 m), base on Y=0, palette roles only.

const SCENES: Dictionary = {
	"res://assets/models/organics/giant_kelp/giant_kelp_h8.tscn": 8.0,
	"res://assets/models/organics/giant_kelp/giant_kelp.tscn": 14.0,
	"res://assets/models/organics/giant_kelp/giant_kelp_h20.tscn": 20.0,
}


func _make(path: String) -> Node3D:
	var n: Node3D = (load(path) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func test_bounds_match_the_height_and_base_on_floor() -> void:
	for path: String in SCENES:
		var h: float = SCENES[path] as float
		var a: Node3D = _make(path)
		expect(a.get_script() == null, "no script on %s" % path)
		var ms: Array[MeshInstance3D] = _meshes(a)
		expect_eq(ms.size(), 1)
		var b: AABB = a.global_transform.affine_inverse() * ms[0].global_transform * ms[0].get_aabb()
		expect_near(b.position.y, 0.0, 1e-3, "base on Y=0 (%s)" % path)
		expect_near(b.end.y, h, h * 0.01, "height %s m" % h)
		expect(b.position.x < 0.0 and b.end.x > 0.0 and b.position.z < 0.0 and b.end.z > 0.0, "bounds enclose the holdfast: %s" % b)
		a.queue_free()


func test_surfaces_are_palette_roles() -> void:
	var a: Node3D = _make("res://assets/models/organics/giant_kelp/giant_kelp.tscn")
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		names.append(mesh.surface_get_material(i).resource_name)
	for role: String in ["seaweed_stipe", "kelp_olive", "kelp_gold"]:
		expect(names.has(role), "%s surface: %s" % [role, names])
	a.queue_free()


func test_triangle_count_in_budget() -> void:
	for path: String in SCENES:
		var a: Node3D = _make(path)
		var mesh: Mesh = _meshes(a)[0].mesh
		var tris: int = 0
		for i: int in mesh.get_surface_count():
			var arrays: Array = mesh.surface_get_arrays(i)
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
			tris += (idx.size() if idx.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		expect(tris > 0 and tris <= 8000, "triangles within budget: %d" % tris)
		a.queue_free()
