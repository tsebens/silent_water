extends TestCase
## The generated scout manipulator arm (M29.10, #2103): loads with no script, nothing lies aft of the flange plane (Z=0),
## the folded arm is centred on X and fits the scout program's envelope when mounted at arm_mount.

const SCENE: String = "res://assets/models/vehicles/scout_manipulator_arm/scout_manipulator_arm.tscn"
const PROGRAM: String = "res://assets/models/vehicles/scout/program.yaml"


func _make() -> Node3D:
	var arm: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(arm)
	return arm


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


func _numbers(section: String, key: String) -> PackedFloat64Array:
	var out: PackedFloat64Array = PackedFloat64Array()
	var in_section: bool = false
	for line: String in FileAccess.get_file_as_string(PROGRAM).split("\n"):
		if not line.begins_with(" ") and not line.is_empty():
			in_section = line.begins_with(section + ":")
		elif in_section and line.strip_edges().begins_with(key + ":"):
			var v: String = line.split(":")[1].split("#")[0].strip_edges().trim_prefix("[").trim_suffix("]")
			for p: String in v.split(","):
				out.append(p.strip_edges().to_float())
			return out
	return out


func _bounds(arm: Node3D) -> AABB:
	var meshes: Array[MeshInstance3D] = []
	_meshes(arm, meshes)
	expect(meshes.size() > 0, "the arm has meshes")
	var total: AABB
	var first: bool = true
	for m: MeshInstance3D in meshes:
		var b: AABB = arm.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
		total = b if first else total.merge(b)
		first = false
	return total


func test_loads_static_with_no_script() -> void:
	var arm: Node3D = _make()
	expect(arm != null, "scene loads")
	expect(_scripts(arm) == 0, "static: no script on any node")
	arm.queue_free()


func test_flange_plane_and_reach() -> void:
	var arm: Node3D = _make()
	var b: AABB = _bounds(arm)
	expect(absf(b.end.z) < 0.001, "the flange's back face is Z=0: %s" % b)
	expect(b.position.z < -0.3 and b.position.z > -1.0, "the folded arm reaches forward 0.3 to 1 m: %s" % b)
	expect(absf(b.position.x + b.end.x) < 0.001, "centred on X: %s" % b)
	arm.queue_free()


func test_fits_the_program_envelope_at_the_mount() -> void:
	var arm: Node3D = _make()
	var b: AABB = _bounds(arm)
	var mount: PackedFloat64Array = _numbers("arm_mount", "position")
	var axis: PackedFloat64Array = _numbers("arm_mount", "axis")
	expect(mount.size() == 3 and axis.size() == 3 and axis[2] < -0.99, "the mount points forward (-Z)")
	var bow_z: float = -_numbers("envelope", "length_m")[0] / 2.0
	var belly_y: float = _numbers("envelope", "belly_y_m")[0]
	expect(mount[2] + b.position.z > bow_z, "stays aft of the bow tip: z %.2f" % (mount[2] + b.position.z))
	expect(mount[1] + b.position.y > belly_y, "stays above the keel's lowest point: y %.2f" % (mount[1] + b.position.y))
	arm.queue_free()


func test_flange_anchor() -> void:
	var arm: Node3D = _make()
	var f: Marker3D = arm.get_node_or_null("Flange") as Marker3D
	expect(f != null and f.position.length() < 0.001, "Flange at the origin")
	arm.queue_free()
