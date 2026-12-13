extends TestCase
## The generated hub junction site (#1294): a static scene of local solids, part instances, the shared dry cube and
## anchors, laid out as the program (assets/models/facilities/hub_junction/program.yaml) has it.

const SCENE: String = "res://assets/models/facilities/hub_junction/hub_junction.tscn"
const TOL: float = 0.1
## Anchor name -> position in the program's site frame (metres).
const VAULT: Vector3 = Vector3(0.0, 2.0, 0.0)
const ANCHORS: Dictionary = {
	&"breaker_bay": Vector3(0.0, 1.0, -3.0),
	&"readout": Vector3(-3.8, 1.1, -3.0),
	&"sub_hover": Vector3(0.0, 5.35, 0.0),
	&"sub_dock": Vector3(0.0, 5.35, 0.0),
	&"vault": VAULT,
	&"beacon": Vector3(4.4, 8.0, 2.4),
}
## The pad is the vault with the cube on it, and the glands.
const PAD: AABB = AABB(Vector3(-84.0, -1.3, -10.5), Vector3(168.0, 10.0, 92.0))


func _aabb_of(root: Node3D, node: Node3D) -> AABB:
	var out: AABB = AABB()
	var first: bool = true
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi: MeshInstance3D = n as MeshInstance3D
			var xf: Transform3D = root.global_transform.affine_inverse() * mi.global_transform
			var box: AABB = xf * mi.mesh.get_aabb()
			out = box if first else out.merge(box)
			first = false
		stack.append_array(n.get_children())
	return out


func _load() -> Node3D:
	var site: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(site)
	return site


func test_every_anchor_sits_at_its_program_position() -> void:
	var site: Node3D = _load()
	for a: StringName in ANCHORS:
		var m: Node = site.get_node_or_null(NodePath(String(a)))
		expect(m is Marker3D, "anchor %s is a Marker3D" % a)
		if m is Marker3D:
			var d: float = (m as Marker3D).position.distance_to(ANCHORS[a] as Vector3)
			expect(d <= TOL, "anchor %s is %.3f m from the program" % [a, d])
	site.queue_free()


func test_dry_cube_is_instanced_at_the_include_position() -> void:
	var site: Node3D = _load()
	var cube: Node3D = site.get_node_or_null("DryCube") as Node3D
	expect(cube != null, "the dry cube is instanced")
	if cube != null:
		# The cube stands on top of the vault (#2401), not on a plinth in front of it.
		expect(Vector2(cube.position.x, cube.position.z).distance_to(Vector2.ZERO) <= TOL, "the cube stands over the vault's centre (%s)" % cube.position)
		expect(absf(cube.position.y - 2.0) <= TOL, "the cube's floor is on the vault's roof, 2.0 m (%.2f)" % cube.position.y)
		var saddle: Marker3D = cube.get_node("dock_saddle") as Marker3D
		var dock: Marker3D = site.get_node("sub_dock") as Marker3D
		expect(dock.position.distance_to(cube.position + saddle.position) <= TOL, "sub_dock is the cube's saddle top (%s)" % dock.position)
	site.queue_free()


func test_no_cables_or_route_markers() -> void:
	var site: Node3D = _load()
	expect(site.get_node_or_null("Cables") == null, "the scene carries no Cables node")
	for c: Node in site.get_children():
		expect(not String(c.name).begins_with("Marker_"), "%s is not a route marker post" % c.name)
	expect(site.find_children("*", "Node3D", true, false).filter(func(n: Node) -> bool: return n.scene_file_path.contains("route_marker")).is_empty(), "no route_marker instance")
	site.queue_free()


func test_glands_mast_and_readout_are_placed() -> void:
	var site: Node3D = _load()
	var glands: int = 0
	for c: Node in site.get_children():
		if String(c.name).begins_with("Gland_"):
			glands += 1
			expect(absf((c as Node3D).position.y) < 0.01, "%s stands on the seabed" % c.name)
	expect(glands == 7, "seven cable glands (%d)" % glands)
	var mast: Node3D = site.get_node("MarkerMast") as Node3D
	expect(Vector2(mast.position.x, mast.position.z).distance_to(Vector2(4.4, 2.4)) <= TOL, "the marker mast is at the program's place")
	expect(absf(mast.position.y - 2.0) <= TOL, "the mast stands on the vault roof (%.2f)" % mast.position.y)
	expect(mast.get_node_or_null("Strobe") != null, "the mast has its Strobe node")
	var readout: Node3D = site.get_node("Readout") as Node3D
	expect(readout.position.distance_to(Vector3(-3.8, 1.1, -3.07)) <= TOL, "the readout housing is on the vault front (%s)" % readout.position)
	expect(readout.global_transform.basis.z.dot(Vector3(0.0, 0.0, -1.0)) > 0.99, "the readout faces the front (-z)")
	site.queue_free()


func test_bounds_and_seating() -> void:
	var site: Node3D = _load()
	var whole: AABB = _aabb_of(site, site)
	expect(PAD.encloses(whole), "the scene's bounds %s sit inside the pad %s" % [whole, PAD])
	var ext: AABB = _aabb_of(site, site.get_node("Exterior") as Node3D)
	expect(absf(ext.position.y + 1.2) < 0.05, "the vault is half-sunk, its base at -1.2 m (%.3f)" % ext.position.y)
	# the exterior also holds the cube's plinth and work light (top 2.1 m); the vault's roof is at 2.0 m
	expect(ext.end.y >= 2.0 and absf(ext.end.y - 2.1) < 0.05, "the exterior tops out at the cube's work light, 2.1 m (%.3f)" % ext.end.y)
	site.queue_free()


func test_no_node_has_a_script() -> void:
	var site: Node3D = _load()
	var stack: Array[Node] = [site]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		# A baked model's root carries SurfaceMaterialMap, which only puts materials on its surfaces (#2397), and the
		# access cube's lock has the shared capsule wall hatch (#2403); neither is the site's own behaviour.
		if n is HingedHatch:
			continue
		expect(n.get_script() == null or n is SurfaceMaterialMap, "%s has no script" % n.name)
		stack.append_array(n.get_children())
	site.queue_free()
