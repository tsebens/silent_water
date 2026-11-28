extends TestCase
## The herring wrapper scene and the swim lab.


func test_swimmer_has_skeleton_and_active_modifier() -> void:
	var s: HerringSwimmer = (load("res://src/creature/herring_swimmer.tscn") as PackedScene).instantiate() as HerringSwimmer
	expect(s != null, "swimmer instantiates")
	if s == null:
		return
	runner.add_child(s)
	var skels: Array[Node] = s.find_children("*", "Skeleton3D", true, false)
	expect(skels.size() == 1, "one Skeleton3D")
	expect(s.modifier != null, "modifier created")
	if s.modifier != null:
		expect(s.modifier.ready_ok, "modifier found every bone")
		expect(s.modifier.active, "modifier active")
		expect(s.modifier.get_parent() == skels[0], "modifier under the skeleton")
		expect(s.modifier.tuning != null, "default tuning set")
	s.free()


func test_lab_runs_three_swimmers_at_three_speeds() -> void:
	var lab: SwimLab = (load("res://src/lab/swim_lab.tscn") as PackedScene).instantiate() as SwimLab
	runner.add_child(lab)
	expect(lab.swimmers.size() == 3, "three swimmers")
	if lab.swimmers.size() == 3:
		expect(lab.swimmers[0].modifier.speed < lab.swimmers[1].modifier.speed, "lazy < cruising")
		expect(lab.swimmers[1].modifier.speed < lab.swimmers[2].modifier.speed, "cruising < fleeing")
		expect(absf(lab.swimmers[0].modifier.get_phase() - lab.swimmers[1].modifier.get_phase()) > 0.0, "own phase each")
	lab.free()
