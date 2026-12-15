extends TestCase
## The generated drone bay site (#1148): a static scene of local solids, the shared dry cube and anchors, laid out as
## the program (assets/models/facilities/drone_bay/program.yaml) has it.

const SCENE: String = "res://assets/models/facilities/drone_bay/drone_bay.tscn"
const TOL: float = 0.1
## Anchor name -> position in the program's site frame (metres).
const ANCHORS: Dictionary = {
	&"cradle_w": Vector3(-4.5, 1.25, 2.0),
	&"cradle_c": Vector3(0.0, 1.25, 2.0),
	&"cradle_e": Vector3(4.5, 1.25, 2.0),
	&"drone_battery": Vector3(-4.1, 2.0, 2.0),
	&"lost_drone": Vector3(-36.0, 0.4, -45.5),
	&"chamber": Vector3(0.0, 2.0, 14.6),
	&"diver_lock": Vector3(3.5, 1.7, 14.6),
	&"sub_hover": Vector3(0.0, 3.85, 14.6),
	&"sub_dock": Vector3(0.0, 3.85, 14.6),
	&"beacon": Vector3(7.5, 9.9, 7.0),
}
## The program's pad (x -16.3..16.3, z -10.3..22) plus the offpad lost drone out to (-36.4, -47).
const PAD: AABB = AABB(Vector3(-36.5, -0.5, -47.1), Vector3(52.9, 12.4, 69.2))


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
	var bay: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(bay)
	return bay


func test_every_anchor_sits_at_its_program_position() -> void:
	var bay: Node3D = _load()
	for a: StringName in ANCHORS:
		var m: Node = bay.get_node_or_null(NodePath(String(a)))
		expect(m is Marker3D, "anchor %s is a Marker3D" % a)
		if m is Marker3D:
			var d: float = (m as Marker3D).position.distance_to(ANCHORS[a] as Vector3)
			expect(d <= TOL, "anchor %s is %.3f m from the program" % [a, d])
	bay.queue_free()


func test_dry_cube_sits_at_the_chamber() -> void:
	var bay: Node3D = _load()
	var cube: Node3D = bay.get_node_or_null("DryCube") as Node3D
	expect(cube != null, "the dry cube is instanced")
	if cube != null:
		expect(cube.position.distance_to(Vector3(0.0, 0.5, 14.6)) <= TOL, "the cube's origin is the chamber's floor centre (%s)" % cube.position)
		var lock: Marker3D = cube.get_node("diver_lock") as Marker3D
		var program: Vector3 = ANCHORS[&"diver_lock"] as Vector3
		var door: Vector3 = cube.position + lock.position
		expect(Vector2(door.x - program.x, door.z - program.z).length() <= TOL, "the cube's lock door is at the program's diver_lock (%s)" % door)
	bay.queue_free()


func test_bounds_sit_inside_the_pad_and_the_lost_drone() -> void:
	var bay: Node3D = _load()
	var whole: AABB = _aabb_of(bay, bay)
	expect(PAD.encloses(whole), "the scene's bounds %s sit inside the pad and the lost drone %s" % [whole, PAD])
	var ext: AABB = _aabb_of(bay, bay.get_node("Exterior") as Node3D)
	# The baked plinth carries a 0.4 m skirt below the seabed, so uneven ground never shows a gap under it.
	expect(ext.position.y <= 0.0 and ext.position.y >= -0.45, "the plinth's skirt is just under the seabed (%.3f)" % ext.position.y)
	expect(ext.encloses(_aabb_of(bay, bay.get_node("Interior") as Node3D)), "the interior is inside the exterior")
	var lost: AABB = _aabb_of(bay, bay.get_node("LostDrone") as Node3D)
	expect(lost.position.z < -40.0, "the lost drone lies off the pad (z %.1f)" % lost.position.z)
	bay.queue_free()


func test_no_node_has_a_script() -> void:
	var bay: Node3D = _load()
	var stack: Array[Node] = [bay]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		# A baked model's root carries SurfaceMaterialMap, which only puts materials on its surfaces (#2397), and the
		# access cube's lock has the shared capsule wall hatch (#2403); neither is the site's own behaviour.
		if n is HingedHatch:
			continue
		expect(n.get_script() == null or n is SurfaceMaterialMap, "%s has no script" % n.name)
		stack.append_array(n.get_children())
	bay.queue_free()


func test_sub_dock_is_the_cube_saddle_top() -> void:
	var bay: Node3D = _load()
	var cube: Node3D = bay.get_node("DryCube") as Node3D
	var dock: Marker3D = bay.get_node("sub_dock") as Marker3D
	var saddle: Marker3D = cube.get_node("dock_saddle") as Marker3D
	expect(dock.position.distance_to(cube.position + saddle.position) <= TOL, "sub_dock is the cube's saddle top (%s vs %s)" % [dock.position, cube.position + saddle.position])
	expect(absf(dock.position.x) <= TOL and absf(dock.position.z - 14.6) <= TOL, "the cube stands at (0, 14.6) behind the hangar (%s)" % dock.position)
	bay.queue_free()


## No cable is modelled (#2465): cube_link runs gland to gland over the plinths, power_in from the cube's north gland off the site.
func test_cables_are_laid_between_glands() -> void:
	var site: Node3D = _load()
	var cables: SiteCables = SiteCables.lay_for(site)
	expect(cables != null, "the site's cables are laid")
	if cables != null:
		var pts: PackedVector3Array = cables.cable_points("power_in")
		var r: float = cables.cable_radius("power_in")
		expect(pts.size() > 10, "power_in is laid (%d samples)" % pts.size())
		if pts.size() > 1:
			var plug: Vector3 = SiteCables.end_of(site, site.get_node("DryCube/Gland_north") as Node3D).tip
			var tail: Vector3 = (site.get_node("Lead_power_in") as Node3D).position
			var last: Vector3 = pts[pts.size() - 1]
			expect(pts[0].distance_to(plug) < 0.02, "power_in starts in its gland (%s)" % pts[0])
			expect(Vector2(last.x - tail.x, last.z - tail.z).length() < 0.05 and last.y < -r, "power_in ends under the seabed at its lead point (%s)" % last)
		var link: PackedVector3Array = cables.cable_points("cube_link")
		expect(link.size() > 4, "cube_link is laid (%d samples)" % link.size())
		for p: Vector3 in link:
			if p.z < 11.9:
				expect(p.y >= 1.0 + cables.cable_radius("cube_link") - 0.02, "cube_link crosses the hangar's plinth on top (y %.3f at %s)" % [p.y, p])
	site.queue_free()
