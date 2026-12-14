extends TestCase
## A site's own cables: laid between pairs of cable glands by the shared cable logic (#2463).

const GLAND: PackedScene = preload("res://assets/models/facility_parts/cable_gland/cable_gland_field.tscn")


func _gland(site: Node3D, gland_name: String, at: Vector3, yaw: float) -> Node3D:
	var g: Node3D = GLAND.instantiate() as Node3D
	g.name = gland_name
	g.transform = Transform3D(Basis(Vector3.UP, yaw), at)
	site.add_child(g)
	return g


## A site with one cable between glands facing each other across 12 m, and a gland with no partner.
func _site() -> Node3D:
	var site: Node3D = Node3D.new()
	_gland(site, "Gland_link_a", Vector3(0.0, 0.0, 0.0), 0.0)
	_gland(site, "Gland_link_b", Vector3(3.0, 0.0, 12.0), PI)
	_gland(site, "Gland_spare_a", Vector3(8.0, 0.0, 0.0), 0.0)
	return site


func test_a_cable_is_a_pair_of_glands() -> void:
	var site: Node3D = _site()
	var found: Dictionary = SiteCables.pairs(site)
	expect(found.size() == 1 and found.has("link"), "one complete pair: %s" % [found.keys()])
	var cables: SiteCables = SiteCables.lay_for(site)
	expect(cables != null and cables.cable_names().size() == 1 and cables.cable_names()[0] == "link", "one cable is laid")
	expect(site.get_node_or_null("SiteCables/Cable_link/Piece_0") != null, "its mesh is under the site")
	site.free()


func test_no_pair_no_cables() -> void:
	var site: Node3D = Node3D.new()
	_gland(site, "Gland_spare_a", Vector3.ZERO, 0.0)
	expect(SiteCables.lay_for(site) == null, "a lone gland gets no cable")
	site.free()


func test_the_cable_runs_from_plug_to_plug() -> void:
	var site: Node3D = _site()
	var cables: SiteCables = SiteCables.lay_for(site)
	var pts: PackedVector3Array = cables.cable_points("link")
	var a: CablePath.End = SiteCables.end_of(site, site.get_node("Gland_link_a") as Node3D)
	var b: CablePath.End = SiteCables.end_of(site, site.get_node("Gland_link_b") as Node3D)
	expect(pts.size() > 10, "the cable has samples (%d)" % pts.size())
	expect(pts[0].distance_to(a.tip) < 0.02, "it starts at the first plug's end (%s, %s)" % [pts[0], a.tip])
	expect(pts[pts.size() - 1].distance_to(b.tip) < 0.02, "it ends at the second plug's end")
	expect(a.axis.distance_to(Vector2(0.0, 1.0)) < 0.001 and b.axis.distance_to(Vector2(0.0, -1.0)) < 0.001, "ends face along +Z of their glands")
	# It leaves each gland along its axis.
	var out: Vector3 = pts[2] - pts[0]
	expect(absf(out.x) < 0.02 and out.z > 0.0, "it leaves the first gland along its axis (%s)" % out)
	site.free()


func test_the_cable_lies_on_the_ground_and_bends_within_its_limit() -> void:
	var site: Node3D = _site()
	var cables: SiteCables = SiteCables.lay_for(site)
	var pts: PackedVector3Array = cables.cable_points("link")
	var radius: float = cables.cable_radius("link")
	var lowest: float = INF
	var mid: Vector3 = pts[pts.size() / 2]
	for p: Vector3 in pts:
		lowest = minf(lowest, p.y)
	expect(lowest > 0.0 and lowest <= radius + 0.001, "it never goes under the ground (lowest centre %.3f)" % lowest)
	expect(mid.y <= radius + 0.001, "it lies on the ground midway (%.3f)" % mid.y)
	var limit: float = 1.0 / CableGauges.bend_radius_for(1)
	var worst: float = 0.0
	for i: int in range(1, pts.size() - 1):
		worst = maxf(worst, GlandLead.curvature_at(Vector2(pts[i - 1].x, pts[i - 1].z), Vector2(pts[i].x, pts[i].z),
				Vector2(pts[i + 1].x, pts[i + 1].z)))
	expect(worst <= limit * 1.25, "no plan bend is tighter than the gauge's (%.3f 1/m, limit %.3f)" % [worst, limit])
	site.free()


func test_gauge_follows_the_gland() -> void:
	var site: Node3D = _site()
	expect(SiteCables.gauge_of(site.get_node("Gland_link_a")) == 1, "a field gland holds a field cable")
	var hub: Node3D = (load("res://assets/models/facility_parts/cable_gland/cable_gland_hub.tscn") as PackedScene).instantiate() as Node3D
	expect(SiteCables.gauge_of(hub) == 3, "a hub gland holds a hub cable")
	hub.free()
	site.free()


## A `Cable_<name>` child names its two glands by path, so one may be inside an instanced part.
func test_a_cable_node_names_glands_by_path() -> void:
	var site: Node3D = Node3D.new()
	_gland(site, "Gland_pod", Vector3.ZERO, 0.0)
	var part: Node3D = Node3D.new()
	part.name = "Cube"
	part.position = Vector3(0.0, 0.0, 9.0)
	site.add_child(part)
	_gland(part, "Gland_south", Vector3(0.0, 0.0, -1.5), PI)
	var link: Node3D = Node3D.new()
	link.name = "Cable_link"
	link.set_meta(&"from", "Gland_pod")
	link.set_meta(&"to", "Cube/Gland_south")
	site.add_child(link)
	var found: Dictionary = SiteCables.pairs(site)
	expect(found.size() == 1 and found.has("link"), "the cable node makes a pair (%s)" % [found.keys()])
	var cables: SiteCables = SiteCables.lay_for(site)
	var pts: PackedVector3Array = cables.cable_points("link")
	var b: CablePath.End = SiteCables.end_of(site, part.get_node("Gland_south") as Node3D)
	expect(absf(b.tip.z - (9.0 - 1.5 - 0.3528)) < 0.001, "the nested gland's plug end is in the site's frame (%s)" % b.tip)
	expect(pts.size() > 5 and pts[pts.size() - 1].distance_to(b.tip) < 0.02, "the cable ends at the nested gland")
	link.set_meta(&"to", "Cube/Missing")
	expect(SiteCables.pairs(site).is_empty(), "a cable node whose gland is missing makes no pair")
	site.free()


func test_a_terrain_not_yet_generated_leaves_the_cable_flat() -> void:
	var site: Node3D = _site()
	var ground: TerrainSite = TerrainSite.new()
	var cables: SiteCables = SiteCables.lay_for(site, ground)
	var pts: PackedVector3Array = cables.cable_points("link")
	expect(pts.size() > 2, "the cable is laid before the terrain has heights")
	var mid: Vector3 = pts[pts.size() / 2]
	expect(absf(mid.y - cables.cable_radius("link")) < 0.05, "and lies on flat ground: y %.3f" % mid.y)
	site.free()
	ground.free()
