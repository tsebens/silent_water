extends TestCase
## The suit lab: the diver walks and hops, the panel edits a copy of the tuning, the observer key swaps cameras.

const PRESET: String = "res://src/player/diver_motion_tuning.tres"


func _lab() -> SuitLab:
	var lab: SuitLab = (load("res://src/lab/suit_lab.tscn") as PackedScene).instantiate() as SuitLab
	lab.scripted = true
	runner.add_child(lab)
	return lab


func test_diver_walks() -> void:
	var lab: SuitLab = _lab()
	for i in 20:
		lab.diver.tick(0.1, Vector2(0, -1))
	expect(lab.diver.motion.position.z < -1.0, "walked forward")
	expect(lab.diver.motion.position.y == 0.0, "stays on the seabed")
	lab.free()


func test_hops_spend_tuned_air() -> void:
	var lab: SuitLab = _lab()
	var t: DiverMotionTuning = lab.tuning
	var drain: float = lab.diver.suit.params.drain_rate * 0.05
	var before: float = lab.diver.suit.air
	lab.diver.tick(0.05, Vector2.ZERO, 0.0, true, false)
	expect_near(lab.diver.suit.air, before - t.burst_up_air_cost - drain, 0.001, "up burst cost")
	expect(lab.diver.motion.velocity.y > 0.0, "rising")
	for i in 100:
		lab.diver.tick(0.05, Vector2.ZERO)
	expect(lab.diver.motion.grounded, "landed")
	before = lab.diver.suit.air
	lab.diver.tick(0.05, Vector2.ZERO, 0.0, false, true)
	expect_near(lab.diver.suit.air, before - t.burst_forward_air_cost - drain, 0.001, "forward burst cost")
	expect(lab.diver.motion.velocity.z < 0.0, "moving forward")
	lab.free()


func test_ledge_needs_a_hop() -> void:
	var lab: SuitLab = _lab()
	lab.diver.motion.position = Vector3(0.0, 0.0, -9.5)
	for i in 40:
		lab.diver.tick(0.05, Vector2(0, -1))
	expect(lab.diver.motion.position.z > -10.6, "walking is stopped by the ledge")
	expect_near(lab.diver.motion.position.y, 0.0)
	lab.diver.tick(0.05, Vector2(0, -1), 0.0, true, false)
	for i in 25:
		lab.diver.tick(0.05, Vector2.ZERO)
	lab.diver.tick(0.05, Vector2.ZERO, 0.0, false, true)
	for i in 100:
		lab.diver.tick(0.05, Vector2.ZERO)
	expect(lab.diver.motion.position.y >= 0.59, "hopped onto the ledge")
	lab.free()


func test_panel_has_row_for_every_exported_float() -> void:
	var lab: SuitLab = _lab()
	var names: Array[StringName] = []
	for prop: Dictionary in DiverMotionTuning.new().get_property_list():
		if (int(prop["usage"]) & PROPERTY_USAGE_EDITOR) != 0 and int(prop["type"]) == TYPE_FLOAT:
			names.append(StringName(prop["name"] as String))
	expect(names.size() >= 20, "tuning has its values")
	for n: StringName in names:
		expect(lab.panel.boxes.has(n), "row for %s" % n)
	expect_eq(lab.panel.boxes.size(), names.size())
	lab.free()


func test_panel_change_writes_to_running_tuning() -> void:
	var lab: SuitLab = _lab()
	lab.panel.set_param(&"walk_speed", 3.1)
	expect_near(lab.diver.motion.tuning.walk_speed, 3.1, 0.001)
	lab.panel.set_param(&"body_height", 1.8)
	expect_near((lab.diver.body.mesh as BoxMesh).size.y, 1.8, 0.001, "body resized")
	lab.free()


func test_lab_edits_a_copy() -> void:
	var lab: SuitLab = _lab()
	var shipped: DiverMotionTuning = load(PRESET) as DiverMotionTuning
	var was: float = shipped.walk_speed
	lab.panel.set_param(&"walk_speed", was + 1.0)
	expect_near(shipped.walk_speed, was, 0.0001, "shipped preset unchanged")
	lab.free()


func test_preset_round_trips() -> void:
	var lab: SuitLab = _lab()
	lab.panel.preset_path = "user://suit_lab_test_preset.tres"
	lab.panel.set_param(&"burst_up_air_cost", 33.0)
	expect_eq(lab.panel.save_preset(), OK)
	var back: DiverMotionTuning = ResourceLoader.load(lab.panel.preset_path, "", ResourceLoader.CACHE_MODE_IGNORE) as DiverMotionTuning
	expect_near(back.burst_up_air_cost, 33.0, 0.0001, "saved value loads back")
	expect_near(back.walk_speed, lab.tuning.walk_speed, 0.0001)
	DirAccess.remove_absolute(lab.panel.preset_path)
	lab.free()


func test_observer_key_swaps_cameras() -> void:
	var lab: SuitLab = _lab()
	expect(lab.diver.camera.current, "diver camera first")
	lab.toggle_observer()
	expect(lab.observer.camera.current and not lab.diver.camera.current, "observer active")
	lab.toggle_observer()
	expect(lab.diver.camera.current and not lab.observer.camera.current, "diver camera back")
	lab.free()
