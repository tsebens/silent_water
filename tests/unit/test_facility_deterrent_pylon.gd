extends TestCase
## The generated deterrent pylon facility scene (brief #1050, program.yaml): anchors at the program's positions, a ring of
## separate lamp nodes on a collar and no single band mesh, and no script on any node.

const SCENE: String = "res://assets/models/facilities/deterrent_pylon/deterrent_pylon.tscn"
const MIN_LAMPS: int = 12
const MAX_LAMP_WIDTH_M: float = 0.6   ## a lamp is a small boss; a band would span metres
const ANCHORS: Dictionary = {
	"CellBay": Vector3(-0.7, 2.6, -1.6),
	"ArmPanel": Vector3(0.7, 2.6, -1.6),
	"Emitter": Vector3(0.0, 14.5, 0.0),
	"LampRing": Vector3(0.0, 11.25, 0.0),
	"NetworkControl": Vector3(0.0, 7.5, 0.0),
}


func _make() -> Node3D:
	var pylon: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(pylon)
	return pylon


func _meshes(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D:
		out.append(n as MeshInstance3D)
	for c: Node in n.get_children():
		_meshes(c, out)


## Scripts in the tree. The baked tower's root carries SurfaceMaterialMap, which only puts materials on its surfaces
## (#2428), so it does not count.
func _scripts(n: Node) -> int:
	var count: int = 1 if n.get_script() != null and not (n is SurfaceMaterialMap) else 0
	for c: Node in n.get_children():
		count += _scripts(c)
	return count


func _lamps(pylon: Node3D) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c: Node in pylon.get_node("LampRing").get_children():
		if c is Node3D and String(c.name).begins_with("Lamp"):
			out.append(c as Node3D)
	return out


func test_loads_and_has_no_script_on_any_node() -> void:
	var pylon: Node3D = _make()
	expect(pylon != null, "scene loads")
	expect(_scripts(pylon) == 0, "static: no script on any node")
	pylon.queue_free()


func test_anchors_are_at_the_programs_positions() -> void:
	var pylon: Node3D = _make()
	for anchor: String in ANCHORS:
		var m: Marker3D = pylon.get_node_or_null(anchor) as Marker3D
		expect(m != null, "%s is a Marker3D" % anchor)
		if m != null:
			var want: Vector3 = ANCHORS[anchor]
			expect(m.position.distance_to(want) < 0.001, "%s at %s, want %s" % [anchor, m.position, want])
	pylon.queue_free()


func test_structure_stands_on_the_pad_within_its_footprint() -> void:
	var pylon: Node3D = _make()
	var meshes: Array[MeshInstance3D] = []
	_meshes(pylon.get_node("Structure"), meshes)
	expect(meshes.size() > 0, "the structure has meshes")
	var total: AABB
	var first: bool = true
	for m: MeshInstance3D in meshes:
		var b: AABB = pylon.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
		total = b if first else total.merge(b)
		first = false
	# The baked plinth carries a 0.4 m skirt below the seabed, so uneven ground never shows a gap under it.
	expect(total.position.y <= 0.0 and total.position.y >= -0.45, "stands on the seabed, its skirt just under it: %s" % total)
	expect(total.end.y > 17.9 and total.end.y < 18.1, "18 m to the mast's tip: %s" % total)
	expect(total.size.x <= 9.05 and total.size.z <= 9.05, "within the plinth's 9 m footprint: %s" % total)
	pylon.queue_free()


func test_lamps_are_separate_nodes_on_a_ring_and_no_band_mesh() -> void:
	var pylon: Node3D = _make()
	var lamps: Array[Node3D] = _lamps(pylon)
	expect(lamps.size() >= MIN_LAMPS, "at least %d lamp nodes, have %d" % [MIN_LAMPS, lamps.size()])
	for i: int in range(lamps.size()):
		expect(lamps[i].name == StringName("Lamp%02d" % i), "lamp %d is named Lamp%02d, is %s" % [i, i, lamps[i].name])
		var meshes: Array[MeshInstance3D] = []
		_meshes(lamps[i], meshes)
		expect(meshes.size() > 0, "%s has its own mesh" % lamps[i].name)
		for m: MeshInstance3D in meshes:
			var s: Vector3 = m.get_aabb().size
			expect(maxf(s.x, maxf(s.y, s.z)) <= MAX_LAMP_WIDTH_M, "%s is a small lamp, not a band: %s" % [lamps[i].name, s])
		var out: Vector3 = lamps[i].position
		expect(absf(out.length() - 2.35) < 0.1, "%s sits on the collar, %.2f m from the axis" % [lamps[i].name, out.length()])
	var ring_meshes: Array[MeshInstance3D] = []
	for c: Node in pylon.get_node("LampRing").get_children():
		if not String(c.name).begins_with("Lamp"):
			_meshes(c, ring_meshes)
	expect(pylon.get_node("LampRing").get_child_count() == lamps.size() and ring_meshes.is_empty(),
		"LampRing holds only the lamps, no band mesh")
	pylon.queue_free()


func test_lamps_can_go_out_one_by_one() -> void:
	var pylon: Node3D = _make()
	var lamps: Array[Node3D] = _lamps(pylon)
	lamps[0].visible = false
	expect(not lamps[0].visible and lamps[1].visible, "hiding one lamp leaves the others lit")
	pylon.queue_free()
