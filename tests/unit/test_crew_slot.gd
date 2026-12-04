extends TestCase
## CrewSlot: the slot sets the band role material and the number on all four plates.

const SCENE: String = "res://assets/models/equipment/hard_suit/hard_suit.tscn"


func _make() -> Array:
	var s: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	var cs: CrewSlot = CrewSlot.new()
	s.add_child(cs)
	runner.add_child(s)
	return [s, cs]


func _band_color(cs: CrewSlot) -> Color:
	var surfaces: Array[Dictionary] = cs.band_surfaces()
	expect(not surfaces.is_empty(), "the suit has a band surface")
	if surfaces.is_empty():
		return Color.BLACK
	var mi: MeshInstance3D = surfaces[0]["mesh"] as MeshInstance3D
	var m: StandardMaterial3D = mi.get_active_material(int(surfaces[0]["surface"])) as StandardMaterial3D
	return m.albedo_color if m != null else Color.BLACK


func test_slot_changes_band_colour_and_numbers() -> void:
	var r: Array = _make()
	var s: Node3D = r[0]
	var cs: CrewSlot = r[1]
	var seen: Array[Color] = []
	for n: int in range(1, 5):
		cs.set_slot(n)
		var c: Color = _band_color(cs)
		var want: Color = (RoleMaterial.lookup("crew_band_%d" % n) as StandardMaterial3D).albedo_color
		expect(c.is_equal_approx(want), "slot %d band has the crew_band_%d colour" % [n, n])
		for prev: Color in seen:
			expect(not prev.is_equal_approx(c), "slot %d band differs from earlier slots" % n)
		seen.append(c)
		var labels: Array[Label3D] = cs.number_labels()
		expect_eq(labels.size(), 4, "four number plates")
		for l: Label3D in labels:
			expect_eq(l.text, str(n), "plate shows %d" % n)
	s.queue_free()


func test_slot_is_clamped() -> void:
	var r: Array = _make()
	var cs: CrewSlot = r[1]
	cs.set_slot(9)
	expect_eq(cs.slot, 4, "clamped high")
	cs.set_slot(0)
	expect_eq(cs.slot, 1, "clamped low")
	(r[0] as Node3D).queue_free()
