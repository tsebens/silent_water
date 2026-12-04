extends TestCase
## The generated scout work-light fixture (M29.11, #2104): loads with no script, stays within the scout program's
## light_fixture envelope, nothing lies behind the base plane (Z=0), the lens faces +Z, and the Base anchor is at the origin.

const SCENE: String = "res://assets/models/vehicles/scout_light_fixture/scout_light_fixture.tscn"
const PROGRAM: String = "res://assets/models/vehicles/scout/program.yaml"


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D:
		out.append(n as MeshInstance3D)
	for c: Node in n.get_children():
		_meshes(c, out)


func _scripts(n: Node) -> int:
	var count: int = 1 if n.get_script() != null else 0
	for c: Node in n.get_children():
		count += _scripts(c)
	return count


func _program_value(key: String) -> float:
	var in_section: bool = false
	for line: String in FileAccess.get_file_as_string(PROGRAM).split("\n"):
		if not line.begins_with(" ") and not line.is_empty():
			in_section = line.begins_with("light_fixture:")
		elif in_section and line.strip_edges().begins_with(key + ":"):
			return line.split(":")[1].split("#")[0].strip_edges().to_float()
	return NAN


func _bounds(n: Node3D) -> AABB:
	var meshes: Array[MeshInstance3D] = []
	_meshes(n, meshes)
	expect(meshes.size() > 0, "the fixture has meshes")
	var total: AABB
	var first: bool = true
	for m: MeshInstance3D in meshes:
		var b: AABB = n.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
		total = b if first else total.merge(b)
		first = false
	return total


func test_loads_static_with_no_script() -> void:
	var n: Node3D = _make()
	expect(n != null, "scene loads")
	expect(_scripts(n) == 0, "static: no script on any node")
	n.queue_free()


func test_within_the_program_envelope() -> void:
	var n: Node3D = _make()
	var b: AABB = _bounds(n)
	var d: float = _program_value("diameter_m")
	var depth: float = _program_value("depth_m")
	expect(b.size.x <= d + 0.001 and b.size.y <= d + 0.001, "no wider than %.3f m: %s" % [d, b])
	expect(b.end.z <= depth + 0.001, "no deeper than %.3f m: %s" % [depth, b])
	expect(absf(b.position.x + b.end.x) < 0.002 and absf(b.position.y + b.end.y) < 0.002, "centred on its axis: %s" % b)
	n.queue_free()


func test_nothing_behind_the_base_plane() -> void:
	var n: Node3D = _make()
	var b: AABB = _bounds(n)
	expect(absf(b.position.z) < 0.001, "the housing sits on Z=0: %s" % b)
	n.queue_free()


func test_lens_faces_out_of_the_base() -> void:
	var n: Node3D = _make()
	var meshes: Array[MeshInstance3D] = []
	_meshes(n, meshes)
	var found: bool = false
	for m: MeshInstance3D in meshes:
		var mesh: Mesh = m.mesh
		for i: int in mesh.get_surface_count():
			var mat: Material = mesh.surface_get_material(i)
			if mat != null and mat.resource_name.contains("lamp_work"):
				found = true
				var b: AABB = n.global_transform.affine_inverse() * m.global_transform * mesh.get_aabb()
				expect(b.end.z > 0.02, "the lens face is well out of the base plane: %s" % b)
	expect(found, "a lamp_work surface exists")
	n.queue_free()


func test_base_anchor() -> void:
	var n: Node3D = _make()
	var a: Marker3D = n.get_node_or_null("Base") as Marker3D
	expect(a != null and a.position.length() < 0.001, "Base at the origin")
	n.queue_free()
