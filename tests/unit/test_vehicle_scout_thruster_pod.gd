extends TestCase
## The generated scout side thruster pod (M29.6, #2099): loads with no script, its meshes match the scout program's pod
## envelope, nothing lies behind the flange plane (X=0), and the Flange and Centre anchors are where the entry says.

const SCENE: String = "res://assets/models/vehicles/scout_thruster_pod/scout_thruster_pod.tscn"
const PROGRAM: String = "res://assets/models/vehicles/scout/program.yaml"
const CENTRE_X: float = 0.35


func _make() -> Node3D:
	var pod: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(pod)
	return pod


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
	var in_pods: bool = false
	for line: String in FileAccess.get_file_as_string(PROGRAM).split("\n"):
		if not line.begins_with(" ") and not line.is_empty():
			in_pods = line.begins_with("pods:")
		elif in_pods and line.strip_edges().begins_with(key + ":"):
			return line.split(":")[1].split("#")[0].strip_edges().to_float()
	return NAN


func _bounds(pod: Node3D) -> AABB:
	var meshes: Array[MeshInstance3D] = []
	_meshes(pod, meshes)
	expect(meshes.size() > 0, "the pod has meshes")
	var total: AABB
	var first: bool = true
	for m: MeshInstance3D in meshes:
		var b: AABB = pod.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
		total = b if first else total.merge(b)
		first = false
	return total


func test_loads_static_with_no_script() -> void:
	var pod: Node3D = _make()
	expect(pod != null, "scene loads")
	expect(_scripts(pod) == 0, "static: no script on any node")
	pod.queue_free()


func test_extent_matches_the_program_envelope() -> void:
	var pod: Node3D = _make()
	var b: AABB = _bounds(pod)
	var length: float = _program_value("length_m")
	var diameter: float = _program_value("diameter_m")
	expect(absf(b.size.z - length) < 0.005, "length along Z is %.3f m, got %.3f" % [length, b.size.z])
	expect(absf(b.size.y - diameter) < 0.005, "height is the diameter %.3f m, got %.3f" % [diameter, b.size.y])
	expect(absf(b.position.y + b.end.y) < 0.005 and absf(b.position.z + b.end.z) < 0.005, "centred on Y and Z: %s" % b)
	pod.queue_free()


func test_nothing_lies_behind_the_flange() -> void:
	var pod: Node3D = _make()
	var b: AABB = _bounds(pod)
	expect(b.position.x > -0.001 and b.position.x < 0.001, "the flange is on X=0: %s" % b)
	expect(absf(b.end.x - 0.55) < 0.005, "reaches out 0.55 m from the flange: %s" % b)
	pod.queue_free()


func test_anchors() -> void:
	var pod: Node3D = _make()
	var f: Marker3D = pod.get_node_or_null("Flange") as Marker3D
	var c: Marker3D = pod.get_node_or_null("Centre") as Marker3D
	expect(f != null and f.position.length() < 0.001, "Flange at the origin")
	expect(c != null and absf(c.position.x - CENTRE_X) < 0.001 and absf(c.position.y) < 0.001 and absf(c.position.z) < 0.001,
		"Centre at the duct's axis, 0.35 m out")
	pod.queue_free()
