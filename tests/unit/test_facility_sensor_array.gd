extends TestCase
## The generated sensor array site (#1141): static, anchors only. Anchors sit at the program's positions
## (assets/models/facilities/sensor_array/program.yaml); six sensor posts, four hatches.

const SCENE: String = "res://assets/models/facilities/sensor_array/sensor_array.tscn"
const PROGRAM: String = "res://assets/models/facilities/sensor_array/program.yaml"
const SERVICE: Dictionary = {
	&"data_coil": Vector3(0.0, 2.4, -2.5), &"reset_panel": Vector3(3.5, 2.2, 0.0),
	&"power_cell": Vector3(-2.5, 2.0, -2.5), &"cable_splice": Vector3(-5.0, 1.6, 0.0),
	&"pod_1": Vector3(-30.0, 1.4, -12.9), &"pod_2": Vector3(-18.0, 1.4, -15.9),
	&"pod_3": Vector3(-6.0, 1.4, -16.9), &"pod_4": Vector3(6.0, 1.4, -16.9),
	&"pod_5": Vector3(18.0, 1.4, -15.9), &"pod_6": Vector3(30.0, 1.4, -12.9),
}
const POSTS: Array[Vector2] = [Vector2(-30, -12), Vector2(-18, -15), Vector2(-6, -16), Vector2(6, -16), Vector2(18, -15), Vector2(30, -12)]


func _load() -> Node3D:
	var site: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(site)
	return site


func _marker(site: Node3D, id: StringName) -> Marker3D:
	return site.get_node_or_null(NodePath(String(id))) as Marker3D


func test_service_point_anchors_sit_at_the_program_positions() -> void:
	var site: Node3D = _load()
	for id: StringName in SERVICE:
		var m: Marker3D = _marker(site, id)
		expect(m != null, "anchor %s exists" % id)
		if m != null:
			expect(m.position.distance_to(SERVICE[id]) < 0.1, "%s at %s, program %s" % [id, m.position, SERVICE[id]])
	site.queue_free()


func test_node_hover_and_beacon_anchors() -> void:
	var site: Node3D = _load()
	var node: Marker3D = _marker(site, &"node")
	var hover: Marker3D = _marker(site, &"sub_hover")
	var beacon: Marker3D = _marker(site, &"beacon")
	expect(node != null and hover != null and beacon != null, "node, sub_hover and beacon anchors exist")
	if node != null and hover != null and beacon != null:
		expect(Vector2(node.position.x, node.position.z).length() < 0.1, "node is at the node's centre in plan (%s)" % node.position)
		expect(Vector2(hover.position.x, hover.position.z).distance_to(Vector2(0, -8)) < 0.1, "sub_hover is over (0, -8) (%s)" % hover.position)
		expect(hover.position.y >= 2.0, "the keel clears the seabed by at least 2.0 m (%.2f)" % hover.position.y)
		expect(beacon.position.distance_to(Vector3(2.5, 14.1, 1.5)) < 0.1, "beacon is the top of the mast (%s)" % beacon.position)
	site.queue_free()


func test_six_posts_in_the_programs_fan_each_turned_to_the_front() -> void:
	var site: Node3D = _load()
	var found: Array[Vector2] = []
	for c: Node in site.get_children():
		if c.name.begins_with("Post"):
			var p: Node3D = c as Node3D
			found.append(Vector2(p.position.x, p.position.z))
			expect(absf(p.position.y) < 0.01, "%s is on the ground" % c.name)
			expect(p.global_transform.basis.z.z < -0.99, "%s's pod face points toward -z" % c.name)
	expect(found.size() == 6, "six post instances (%d)" % found.size())
	for want: Vector2 in POSTS:
		var ok: bool = false
		for f: Vector2 in found:
			ok = ok or f.distance_to(want) < 0.1
		expect(ok, "a post at %s" % want)
	site.queue_free()


func test_hatch_centres_are_on_their_service_points() -> void:
	var site: Node3D = _load()
	for id: StringName in [&"data_coil", &"reset_panel", &"power_cell", &"cable_splice"]:
		var hatch: Node3D = site.get_node_or_null(NodePath("Hatch_%s" % id)) as Node3D
		expect(hatch != null, "hatch for %s" % id)
		if hatch != null:
			var centre: Node3D = hatch.get_node("Centre") as Node3D
			expect(centre.global_position.distance_to(SERVICE[id]) < 0.05, "%s hatch centre %s, point %s" % [id, centre.global_position, SERVICE[id]])
	var pod: Node3D = site.get_node("Post1") as Node3D
	var pod_centre: Node3D = pod.get_node("PodHatch") as Node3D
	expect(pod_centre.global_position.distance_to(SERVICE[&"pod_1"]) < 0.1, "pod_1's hatch is at its service point (%s)" % pod_centre.global_position)
	site.queue_free()


func test_no_node_has_a_script() -> void:
	var site: Node3D = _load()
	var stack: Array[Node] = [site]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		# The baked node building's root carries SurfaceMaterialMap, which only puts materials on its surfaces (#2427).
		expect(n.get_script() == null or n is SurfaceMaterialMap, "%s has no script" % n.name)
		stack.append_array(n.get_children())
	site.queue_free()


## The model builds no cables: every post's cable is a pair of glands, laid between them when the site is placed (#2464).
func test_cables_are_gland_pairs_laid_clear_of_the_building() -> void:
	var site: Node3D = _load()
	expect(site.get_node_or_null("Cables") == null, "the scene carries no built cables")
	var found: Dictionary = SiteCables.pairs(site)
	expect(found.size() == 7, "seven cables: one per post and the network feed (%d)" % found.size())
	expect(site.get_node_or_null("Gland_power_in") != null, "the network feed's gland is on the plinth")
	var cables: SiteCables = SiteCables.lay_for(site)
	# The node's plinth, in plan: nothing but a cable's first step out of its gland is over it.
	var plinth: Rect2 = Rect2(-5.0, -4.0, 10.0, 8.0)
	for n: int in range(1, 7):
		var cable: String = "cable_%d" % n
		var pts: PackedVector3Array = cables.cable_points(cable)
		expect(pts.size() > 10, "%s is laid" % cable)
		if pts.is_empty():
			continue
		var post: Node3D = site.get_node("Post%d" % n) as Node3D
		var a: Vector3 = pts[0]
		var b: Vector3 = pts[pts.size() - 1]
		expect(absf(a.z + 4.35) < 0.05 and plinth.grow(0.5).has_point(Vector2(a.x, a.z)), "%s starts at its plinth gland (%s)" % [cable, a])
		expect(Vector2(b.x - post.position.x, b.z - post.position.z).length() < 1.5, "%s ends at its post (%s)" % [cable, b])
		var inside: int = 0
		for p: Vector3 in pts:
			if plinth.grow(-0.01).has_point(Vector2(p.x, p.z)):
				inside += 1
		expect(inside == 0, "%s does not pass through the building (%d samples inside the plinth)" % [cable, inside])
	site.free()


## The network feed is a lead from its gland on the plinth off the site (#2465).
func test_power_in_is_a_lead_off_the_site() -> void:
	var site: Node3D = _load()
	var cables: SiteCables = SiteCables.lay_for(site)
	expect(cables != null, "the site's cables are laid")
	if cables != null:
		var pts: PackedVector3Array = cables.cable_points("power_in")
		var r: float = cables.cable_radius("power_in")
		expect(pts.size() > 10, "power_in is laid (%d samples)" % pts.size())
		if pts.size() > 1:
			var plug: Vector3 = SiteCables.end_of(site, site.get_node("Gland_power_in") as Node3D).tip
			var tail: Vector3 = (site.get_node("Lead_power_in") as Node3D).position
			var last: Vector3 = pts[pts.size() - 1]
			expect(pts[0].distance_to(plug) < 0.02, "power_in starts in its gland (%s)" % pts[0])
			expect(Vector2(last.x - tail.x, last.z - tail.z).length() < 0.05 and last.y < -r, "power_in ends under the seabed at its lead point (%s)" % last)
	site.queue_free()
