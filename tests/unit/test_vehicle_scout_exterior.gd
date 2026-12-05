extends TestCase
## The scout's exterior assembly (M29.12, #2105): a static scene with no script that instances the hull shell and every component
## at its frame from the program, each light its own node, the pods mirrored.

const SCENE: String = "res://assets/models/vehicles/scout_exterior/scout_exterior.tscn"
const DOME_LIGHTS: Array[String] = ["Light_Dome_00", "Light_Dome_01", "Light_Dome_02", "Light_Dome_03", "Light_Dome_04"]
const NAV_ROLES: Dictionary = {"Light_Nav_Port": "indicator_alarm", "Light_Nav_Starboard": "indicator_ok"}
const PARTS: Array[String] = ["Hull", "Dome", "RoofInsert", "ModulePlate", "PodStarboard", "PodPort", "SternDuct", "Arm"]


func _load() -> Node3D:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	return root


func _meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append(node as MeshInstance3D)
	for c: Node in node.get_children():
		_meshes(c, out)


func _bounds(node: Node3D, relative_to: Node3D) -> AABB:
	var meshes: Array[MeshInstance3D] = []
	_meshes(node, meshes)
	var out: AABB = AABB()
	var first: bool = true
	for m: MeshInstance3D in meshes:
		var b: AABB = relative_to.global_transform.affine_inverse() * m.global_transform * m.mesh.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


func test_scene_loads_without_a_script() -> void:
	var root: Node3D = _load()
	expect(root.get_script() == null, "no script on the root")
	for part: String in PARTS:
		expect(root.get_node_or_null(part) != null, "%s is present" % part)
	root.queue_free()


func test_each_light_is_its_own_node() -> void:
	var root: Node3D = _load()
	var seen: Dictionary = {}
	for name: String in DOME_LIGHTS + ["Light_Nav_Port", "Light_Nav_Starboard", "Light_Nav_Stern"]:
		var n: Node3D = root.get_node_or_null(name) as Node3D
		expect(n != null and n.get_parent() == root, "%s is a direct child" % name)
		if n == null:
			continue
		var b: AABB = _bounds(n, root)
		expect(b.size.length() > 0.01, "%s has geometry" % name)
		seen[name] = b
	var names: Array = seen.keys()
	for i: int in names.size():
		for j: int in range(i + 1, names.size()):
			var a: AABB = seen[names[i]]
			var c: AABB = seen[names[j]]
			expect(not a.grow(-0.005).intersects(c.grow(-0.005)), "%s and %s are apart" % [names[i], names[j]])
	root.queue_free()


func _roles(node: Node) -> Array[String]:
	var meshes: Array[MeshInstance3D] = []
	_meshes(node, meshes)
	var out: Array[String] = []
	for m: MeshInstance3D in meshes:
		for i: int in m.mesh.get_surface_count():
			var mat: Material = m.mesh.surface_get_material(i)
			if mat != null:
				out.append(mat.resource_name)
	return out


func _has_role(node: Node, role: String) -> bool:
	for r: String in _roles(node):
		if r.contains(role):
			return true
	return false


func test_nav_lights_use_the_indicator_roles() -> void:
	var root: Node3D = _load()
	for name: String in NAV_ROLES:
		expect(_has_role(root.get_node(name), NAV_ROLES[name]), "%s has a %s lens" % [name, NAV_ROLES[name]])
	expect(_has_role(root.get_node("Light_Nav_Stern"), "lamp_work"), "the stern light's lens is white (lamp_work)")
	root.queue_free()


func test_dome_lights_use_the_work_light_fixture() -> void:
	var root: Node3D = _load()
	for name: String in DOME_LIGHTS:
		expect(_has_role(root.get_node(name), "lamp_work"), "%s has a lamp_work lens" % name)
	root.queue_free()


func test_pods_are_present_and_mirrored() -> void:
	var root: Node3D = _load()
	var sb: Node3D = root.get_node("PodStarboard") as Node3D
	var pt: Node3D = root.get_node("PodPort") as Node3D
	expect(absf(sb.position.x + pt.position.x) < 0.001, "the pods sit at opposite x: %s %s" % [sb.position, pt.position])
	expect(absf(sb.position.y - pt.position.y) < 0.001 and absf(sb.position.z - pt.position.z) < 0.001, "same height and station")
	expect(sb.position.x > 1.0 and pt.position.x < -1.0, "each is on its own side")
	var bs: AABB = _bounds(sb, root)
	var bp: AABB = _bounds(pt, root)
	expect(absf(bs.position.x + bp.end.x) < 0.002 and absf(bs.end.x + bp.position.x) < 0.002, "the port pod's box mirrors the starboard's: %s %s" % [bs, bp])
	expect(absf(bs.position.y - bp.position.y) < 0.002 and absf(bs.size.z - bp.size.z) < 0.002, "and matches in height and length")
	root.queue_free()


func test_size_matches_the_program() -> void:
	var root: Node3D = _load()
	var hull: AABB = _bounds(root.get_node("Hull") as Node3D, root)
	expect(hull.size.z >= 6.8 and hull.size.z <= 8.5, "hull shell 6.8 to 8.5 m long (%.2f)" % hull.size.z)
	expect(hull.size.x >= 3.3 and hull.size.x <= 3.7, "hull width 3.3 to 3.7 m (%.2f)" % hull.size.x)
	expect(hull.size.y >= 4.4 and hull.size.y <= 4.8, "hull height about 4.6 m (%.2f)" % hull.size.y)
	var whole: AABB = _bounds(root, root)
	expect(whole.size.z >= 7.5 and whole.size.z <= 8.5, "the whole is 7.5 to 8.5 m long (%.2f)" % whole.size.z)
	root.queue_free()


func test_parts_sit_on_their_seats() -> void:
	var root: Node3D = _load()
	var dome: Node3D = root.get_node("Dome") as Node3D
	expect(dome.position.is_equal_approx(Vector3(0.0, -0.45, -2.7)), "the dome's ring centre")
	expect((root.get_node("RoofInsert") as Node3D).position.is_equal_approx(Vector3(0.0, 2.5, -0.3)), "the roof insert at the roof hatch")
	expect((root.get_node("ModulePlate") as Node3D).position.is_equal_approx(Vector3(1.8, 0.9, -1.8)), "the module plate at its seat")
	var duct: AABB = _bounds(root.get_node("SternDuct") as Node3D, root)
	expect(absf(duct.end.z - 4.0) < 0.01, "the stern duct's lip is at z 4 (%.3f)" % duct.end.z)
	root.queue_free()
