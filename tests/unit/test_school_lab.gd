extends TestCase
## The school lab: loads, spawns the default school, and its panel drives the running school.


func _lab() -> SchoolLab:
	var lab: SchoolLab = (load("res://src/lab/school_lab.tscn") as PackedScene).instantiate() as SchoolLab
	runner.add_child(lab)
	return lab


func test_lab_spawns_twelve_fish() -> void:
	var lab: SchoolLab = _lab()
	expect(lab.school.fish.size() == 12, "12 fish")
	expect(lab.panel != null and lab.panel.boxes.size() == SchoolLabPanel.ROWS.size(), "panel has a row per parameter")
	lab.free()


func test_lab_does_not_edit_the_saved_tuning() -> void:
	var lab: SchoolLab = _lab()
	lab.panel.set_param(&"circle_radius", 33.0)
	var saved: SchoolTuning = load("res://src/creature/herring_school_tuning.tres") as SchoolTuning
	expect(saved.circle_radius != 33.0, "saved resource untouched")
	lab.free()


func test_count_is_applied() -> void:
	var lab: SchoolLab = _lab()
	lab.panel.set_param(&"count", 20.0)
	expect(lab.school.fish.size() == 20, "20 fish after the change")
	expect(lab.school.state.count() == 20, "sim has 20 agents")
	lab.panel.set_param(&"count", 5.0)
	expect(lab.school.fish.size() == 5, "5 fish")
	lab.free()


func test_radius_and_noise_are_applied() -> void:
	var lab: SchoolLab = _lab()
	lab.panel.set_param(&"circle_radius", 30.0)
	lab.panel.set_param(&"radius_noise_amplitude", 0.0)
	lab.panel.set_param(&"height_noise_amplitude", 0.0)
	var t: SchoolTuning = lab.school.tuning
	expect_near(t.circle_radius, 30.0, 0.001)
	expect_near(SchoolSim.guide_radius(lab.school.state, t), 30.0, 0.001, "guide uses the new radius with no noise")
	lab.free()


func test_weights_are_applied_to_the_running_sim() -> void:
	var lab: SchoolLab = _lab()
	for p: StringName in [&"repulsion_weight", &"orientation_weight", &"attraction_weight", &"guide_weight"]:
		lab.panel.set_param(p, 1.75)
		expect_near(float(lab.school._sim_tuning.get(p)), 1.75, 0.001, "%s reaches the sim" % p)
	lab.free()
