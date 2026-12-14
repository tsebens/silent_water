extends TestCase
## The generated automated lab site (#1159): a static scene of GLBs, instances and anchors, built from the program in
## assets/models/facilities/automated_lab/program.yaml. Anchors sit at the program's positions; six science modules.

const SCENE: String = "res://assets/models/facilities/automated_lab/automated_lab.tscn"
## Program positions, metres, site frame (y up, front toward -z). sub_hover's y is the sub's keel (resting on the cube roof saddle).
const ANCHORS: Dictionary = {
	&"carousel_hatch": Vector3(1.45, 0.95, 0.0),
	&"power_cell": Vector3(-1.45, 0.95, 0.0),
	&"intake_head": Vector3(1.68, 1.2, 1.2),
	&"diver_lock": Vector3(3.5, 1.7, 10.0),
	&"chamber": Vector3(0.0, 2.0, 10.0),
	&"sub_hover": Vector3(0.0, 3.85, 10.0),
	&"beacon": Vector3(-0.9, 2.26, 0.0),
	&"module_1": Vector3(-0.5, 1.1, -0.45),
	&"module_2": Vector3(0.0, 1.1, -0.45),
	&"module_3": Vector3(0.5, 1.1, -0.45),
	&"module_4": Vector3(-0.5, 1.1, 0.45),
	&"module_5": Vector3(0.0, 1.1, 0.45),
	&"module_6": Vector3(0.5, 1.1, 0.45),
}
const MODULE_SCENES: Array[String] = ["scan_module", "sweep_module", "probe_module", "camera_module"]


func _load() -> Node3D:
	var lab: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(lab)
	return lab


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


func test_every_anchor_is_where_the_program_puts_it() -> void:
	var lab: Node3D = _load()
	for a: StringName in ANCHORS:
		var m: Node = lab.get_node_or_null(NodePath(String(a)))
		expect(m is Marker3D, "anchor %s is a Marker3D" % a)
		if m is Marker3D:
			var want: Vector3 = ANCHORS[a]
			var got: Vector3 = (m as Marker3D).position
			expect(got.distance_to(want) <= 0.1, "anchor %s at %s, the program has %s" % [a, got, want])
	lab.queue_free()


func test_the_cube_keeps_its_own_anchors() -> void:
	var lab: Node3D = _load()
	var cube: Node = lab.get_node_or_null("DryCube")
	expect(cube != null, "the dry cube is instanced")
	if cube != null:
		for a: String in ["chamber", "diver_lock", "console", "breakers", "data_coil", "locker"]:
			expect(cube.get_node_or_null(a) is Marker3D, "the cube's own anchor %s is reachable" % a)
		var chamber: Vector3 = (cube.get_node("chamber") as Node3D).global_position
		expect(chamber.distance_to(ANCHORS[&"chamber"]) <= 0.1, "the cube's chamber is the lab's chamber (%s)" % chamber)
	lab.queue_free()


func test_six_module_anchors_each_hold_a_module_scene() -> void:
	var lab: Node3D = _load()
	var seen: Dictionary = {}
	for n: int in range(1, 7):
		var bay: Node3D = lab.get_node("module_%d" % n) as Node3D
		var mod: Node = bay.get_node_or_null("Module")
		expect(mod != null, "module_%d holds a module" % n)
		if mod == null:
			continue
		var path: String = mod.scene_file_path
		var ok: bool = false
		for s: String in MODULE_SCENES:
			if path.ends_with("/%s.tscn" % s):
				ok = true
				seen[s] = true
		expect(ok, "module_%d is a science module scene (%s)" % [n, path])
		# the module faces out of the 45 degree face and its up runs up the slope
		var normal: Vector3 = bay.global_transform.basis.z.normalized()
		expect(absf(normal.y - 0.7071) < 0.01, "module_%d faces up at 45 degrees (%s)" % [n, normal])
		expect(signf(normal.z) == (-1.0 if n <= 3 else 1.0), "module_%d faces its own side" % n)
	expect(seen.size() >= 3, "the six modules are a mix (%d kinds)" % seen.size())
	lab.queue_free()


func test_hatches_sit_on_the_gable_ends() -> void:
	var lab: Node3D = _load()
	for pair: Array in [["CarouselHatch", &"carousel_hatch"], ["CellHatch", &"power_cell"]]:
		var hatch: Node3D = lab.get_node(String(pair[0])) as Node3D
		var centre: Node3D = hatch.get_node("Centre") as Node3D
		var want: Vector3 = ANCHORS[pair[1]]
		expect(absf(centre.global_position.y - want.y) < 0.01, "%s centre is at the point's height (%.3f)" % [pair[0], centre.global_position.y])
		expect(absf(centre.global_position.x - want.x) < 0.02 and absf(centre.global_position.z - want.z) < 0.02,
				"%s is on its service point" % pair[0])
		var stand_off: float = centre.global_position.y - 0.3
		expect(stand_off >= 0.6 and stand_off <= 1.8, "%s centre is in the working band (%.2f m)" % [pair[0], stand_off])
	lab.queue_free()


func test_site_bounds() -> void:
	var lab: Node3D = _load()
	var ext: AABB = _aabb_of(lab, lab.get_node("Exterior") as Node3D)
	# The baked plinths carry a skirt below the seabed.
	expect(ext.position.y <= 0.05 and ext.position.y >= -0.45, "the plinth is on the ground (%.3f)" % ext.position.y)
	expect(absf(ext.position.x + 2.6) < 0.1 and absf(ext.end.x - 3.9) < 0.1, "the plinths span x -2.6..3.9 (%s)" % ext)
	var pod: AABB = _aabb_of(lab, lab.get_node("Pod") as Node3D)
	expect(absf(pod.end.y - 1.62) < 0.15, "the ribbed ridge tops out near 1.6 m (%.3f)" % pod.end.y)
	var masts: AABB = _aabb_of(lab, lab.get_node("Masts") as Node3D)
	expect(absf(masts.end.y - 2.32) < 0.05, "the beacon tops the ridge mast at 2.32 m (%.3f)" % masts.end.y)
	lab.queue_free()


func test_no_node_has_a_script_of_its_own() -> void:
	var lab: Node3D = _load()
	for n: String in ["Exterior", "Pod", "Masts", "DryCube"]:
		# The baked pod's root carries SurfaceMaterialMap, which only puts materials on its surfaces.
		var node: Node = lab.get_node(n)
		expect(node.get_script() == null or node is SurfaceMaterialMap, "%s has no script" % n)
	expect(lab.get_script() == null, "the lab has no script")
	lab.queue_free()


## The link to the access cube is laid gland to gland (#2465): the pod's gland, on a gable end clear of the module faces, to the cube's south one.
func test_lab_link_is_laid_between_the_pod_and_the_cube() -> void:
	var lab: Node3D = _load()
	expect(lab.get_node_or_null("DryCube/Gland_south") != null and lab.get_node_or_null("DryCube/Gland_north") != null,
			"the access cube carries a gland on each side")
	var found: Dictionary = SiteCables.pairs(lab)
	expect(found.has("lab_link"), "lab_link is a pair of glands (%s)" % [found.keys()])
	var cables: SiteCables = SiteCables.lay_for(lab)
	var pts: PackedVector3Array = cables.cable_points("lab_link") if cables != null else PackedVector3Array()
	expect(pts.size() > 10, "lab_link is laid (%d samples)" % pts.size())
	if pts.size() > 1:
		var a: Vector3 = pts[0]
		var b: Vector3 = pts[pts.size() - 1]
		expect(absf(a.x + 1.553) < 0.05 and absf(a.z - 0.65) < 0.05, "it leaves the pod's west gable end, clear of the module faces (%s)" % a)
		expect(absf(b.x) < 0.05 and absf(b.z - 8.21) < 0.1 and b.y > 0.6, "it ends in the cube's south gland, above its plinth (%s)" % b)
	lab.queue_free()


## The line to the network is a lead from the cube's north gland off the site (#2465); nothing is modelled.
func test_network_in_is_a_lead_from_the_cube_off_the_site() -> void:
	var site: Node3D = _load()
	var cables: SiteCables = SiteCables.lay_for(site)
	expect(cables != null, "the site's cables are laid")
	if cables != null:
		expect(site.get_node_or_null("Cables") == null, "the scene carries no built cables")
		var pts: PackedVector3Array = cables.cable_points("network_in")
		var r: float = cables.cable_radius("network_in")
		expect(pts.size() > 10, "network_in is laid (%d samples)" % pts.size())
		if pts.size() > 1:
			var plug: Vector3 = SiteCables.end_of(site, site.get_node("DryCube/Gland_north") as Node3D).tip
			var tail: Vector3 = (site.get_node("Lead_network_in") as Node3D).position
			var last: Vector3 = pts[pts.size() - 1]
			expect(pts[0].distance_to(plug) < 0.02, "network_in starts in its gland (%s)" % pts[0])
			expect(Vector2(last.x - tail.x, last.z - tail.z).length() < 0.05 and last.y < -r, "network_in ends under the seabed at its lead point (%s)" % last)
			for p: Vector3 in pts:
				if p.z < 12.0:
					expect(p.y >= 0.5 + r - 0.02, "network_in crosses the cube's plinth on top (y %.3f at %s)" % [p.y, p])
	site.queue_free()
