extends TestCase
## The docking collar facility part (#2381): a flange on the mount face (Z=0), a drum standing out along +Z with a
## seal ring round the clear bore, the lit ring as its own node, and the Seal and Hatch anchors.

const SCENE: String = "res://assets/models/facility_parts/docking_collar/docking_collar.tscn"
const TRIANGLE_BUDGET: int = 5200
## The sub's dorsal hatch (m) and the margin a collar's bore keeps round it (cadkit facility_checks).
const DORSAL_HATCH_M: float = 0.75
const COLLAR_MARGIN_M: float = 0.2
## What mates with it: the scout's roof insert and the workhorse's tower top, across (m).
const SCOUT_INSERT_M: float = 1.3
const TOWER_TOP_M: float = 1.7


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _bounds(n: Node3D, under: Node = null) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for m: Node in (n if under == null else under).find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _triangles(root: Node) -> int:
	var total: int = 0
	for m: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (m as MeshInstance3D).mesh
		for s: int in mesh.get_surface_count():
			total += (mesh.surface_get_array_len(s) if mesh.surface_get_array_index_len(s) == 0 else mesh.surface_get_array_index_len(s)) / 3
	return total


## Whether any vertex of the meshes under [param under] lies within [param radius] of the Z axis.
func _reaches_axis(n: Node3D, radius: float) -> bool:
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var to_root: Transform3D = n.global_transform.affine_inverse() * mi.global_transform
		for s: int in mi.mesh.get_surface_count():
			for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
				var p: Vector3 = to_root * v
				if Vector2(p.x, p.y).length() < radius:
					return true
	return false


func test_loads_static_with_its_lamp_and_anchors() -> void:
	var n: Node3D = _make()
	expect(n.get_script() == null, "the collar has no script")
	expect(n.get_node_or_null(^"Body") != null, "has a Body")
	expect(n.get_node_or_null(^"Lamp") != null, "the lit ring is its own node")
	var seal: Node3D = n.get_node_or_null(^"Seal") as Node3D
	var hatch: Node3D = n.get_node_or_null(^"Hatch") as Node3D
	expect(seal != null and hatch != null, "has the Seal and Hatch anchors")
	if seal != null and hatch != null:
		expect(hatch.position.is_zero_approx(), "Hatch is the bore's centre on the mount face: %s" % hatch.position)
		expect(absf(seal.position.x) < 0.001 and absf(seal.position.y) < 0.001 and seal.position.z > 0.2, "Seal is on the axis, out from the mount face: %s" % seal.position)
	n.queue_free()


func test_sits_on_the_mount_face_centred_and_within_budget() -> void:
	var n: Node3D = _make()
	var box: AABB = _bounds(n)
	expect(absf(box.position.z) < 0.001, "the flange's back is on Z=0: %s" % box)
	expect(absf(box.get_center().x) < 0.001 and absf(box.get_center().y) < 0.001, "centred on the bore's axis: %s" % box)
	expect(box.size.x <= 2.2 + 0.001 and box.size.y <= 2.2 + 0.001, "within its 2.2 m footprint: %s" % box)
	expect(box.end.z <= 0.4 + 0.001, "stands at most 0.4 m out: %s" % box)
	var tris: int = _triangles(n)
	expect(tris <= TRIANGLE_BUDGET, "%d triangles; budget %d" % [tris, TRIANGLE_BUDGET])
	n.queue_free()


func test_bore_takes_the_dorsal_hatch_and_the_seal_takes_both_subs() -> void:
	var n: Node3D = _make()
	var clear: float = DORSAL_HATCH_M + COLLAR_MARGIN_M
	expect(not _reaches_axis(n, clear / 2.0), "nothing within the %.2f m the dorsal hatch needs" % clear)
	expect(not _reaches_axis(n, 0.55 - 0.001), "the bore is 1.1 m clear")
	var seal: Node3D = n.get_node(^"Seal") as Node3D
	var lamp: AABB = _bounds(n, n.get_node(^"Lamp"))
	expect(lamp.end.z < seal.position.z, "the lit ring is below the seal's face, so a hatch ring bears on the seal")
	# The lugs are the only parts past the seal's face; the tower top must pass between them.
	var past: float = INF
	for m: Node in n.get_node(^"Body").find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		for s: int in mi.mesh.get_surface_count():
			for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
				var p: Vector3 = n.global_transform.affine_inverse() * mi.global_transform * v
				if p.z > seal.position.z + 0.001:
					past = minf(past, Vector2(p.x, p.y).length())
	expect(past >= TOWER_TOP_M / 2.0, "the lugs stand outside the %.1f m tower top: nearest %.3f m from the axis" % [TOWER_TOP_M, past])
	expect(SCOUT_INSERT_M / 2.0 > 0.58 and SCOUT_INSERT_M / 2.0 < 0.76, "the scout's insert rim lands on the seal ring")
	n.queue_free()


func test_baked_maps_feed_the_worn_looks() -> void:
	for kind: String in ["normal", "ao", "edges"]:
		expect(ResourceLoader.exists("res://assets/models/facility_parts/docking_collar/docking_collar_body_%s.png" % kind), "the body has its baked %s map" % kind)
	var n: Node3D = _make()
	var worn: int = 0
	var sub_paints: int = 0
	for m: Node in n.get_node(^"Body").find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		for s: int in mi.mesh.get_surface_count():
			var mat: MaterialInstance = mi.get_active_material(s) as MaterialInstance
			if mat != null:
				worn += 1
				var sub_paint: bool = mat.get_parent_shader().resource_path.ends_with("edge_wear_paint.gdshader")
				sub_paints += 1 if sub_paint else 0
				expect(mat.overrides.has(&"wear_map" if sub_paint else &"edge_map"), "surface %d: the look has this part's wear mask" % s)
	expect_eq(sub_paints, 1, "the flange wears as the sub's hull does (edge_wear_paint)")
	expect_eq(worn, 3, "the painted drum, the flange and the seal use worn looks fed by the maps")
	n.queue_free()
