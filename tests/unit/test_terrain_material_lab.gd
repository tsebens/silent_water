extends TestCase
## The terrain material lab: lane weights, the lane, view and light controls, and the sheet arguments.


func _lab() -> TerrainMaterialLab:
	var lab: TerrainMaterialLab = (load("res://src/lab/terrain_material_lab.tscn") as PackedScene).instantiate() as TerrainMaterialLab
	lab.scripted = true
	runner.add_child(lab)
	return lab


func test_pure_lanes_are_one_layer() -> void:
	var pure: Dictionary = {0: TerrainLayerWeights.MUD, 2: TerrainLayerWeights.SAND, 4: TerrainLayerWeights.GRAVEL, 6: TerrainLayerWeights.ROCK}
	for index: int in pure:
		var w: PackedFloat32Array = TerrainMaterialLab.weights_at(TerrainMaterialLab.lane_x(index), 0.5)
		expect_near(w[int(pure[index])], 1.0, 0.0001, "%s lane centre is pure" % TerrainMaterialLab.LANES[index])


func test_weights_sum_to_one_and_meet_at_borders() -> void:
	var half: float = TerrainMaterialLab.LANES.size() * TerrainMaterialLab.LANE_WIDTH_M * 0.5
	var x: float = -half
	while x <= half:
		var w: PackedFloat32Array = TerrainMaterialLab.weights_at(x, 0.3)
		var sum: float = 0.0
		for v: float in w:
			sum += v
		expect_near(sum, 1.0, 0.0001, "sum at x=%.1f" % x)
		x += 0.5
	for border: int in range(1, TerrainMaterialLab.LANES.size()):
		var bx: float = -half + border * TerrainMaterialLab.LANE_WIDTH_M
		var a: PackedFloat32Array = TerrainMaterialLab.weights_at(bx - 0.001, 0.3)
		var b: PackedFloat32Array = TerrainMaterialLab.weights_at(bx + 0.001, 0.3)
		for i: int in range(TerrainLayerWeights.COUNT):
			expect_near(a[i], b[i], 0.01, "no step at border %d, layer %d" % [border, i])


func test_mix_lanes_hold_two_layers() -> void:
	var mid: PackedFloat32Array = TerrainMaterialLab.lane_weights(1, 0.5, 0.0)
	expect_near(mid[TerrainLayerWeights.MUD], 0.5, 0.0001, "mud to sand is half mud midway")
	expect_near(mid[TerrainLayerWeights.SAND], 0.5, 0.0001, "and half sand")
	expect_near(TerrainMaterialLab.lane_weights(3, 0.5, 0.0)[TerrainLayerWeights.SAND], 1.0, 0.0001, "sand between gravel patches")
	expect_near(TerrainMaterialLab.lane_weights(3, 0.5, 1.0)[TerrainLayerWeights.GRAVEL], 1.0, 0.0001, "gravel in a patch")


func test_lane_and_view_place_the_camera() -> void:
	var lab: TerrainMaterialLab = _lab()
	lab.set_lane(4)
	lab.set_view(0)
	expect_near(lab.camera.position.x, TerrainMaterialLab.lane_x(4), 0.001, "over the gravel lane")
	var ground: float = lab.height(lab.camera.position.x, lab.camera.position.z)
	expect_near(lab.camera.position.y - ground, 1.7, 0.001, "at the diver's eye height")
	lab.set_view(2)
	expect_near(lab.camera.position.y - ground, 20.0, 0.001, "20 m up")
	lab.set_view(3)
	expect(lab.view == 0, "views wrap")
	lab.set_lane(99)
	expect(lab.lane == TerrainMaterialLab.LANES.size() - 1, "lane is clamped")
	lab.free()


func test_light_switches_lamp_and_sun() -> void:
	var lab: TerrainMaterialLab = _lab()
	expect(lab.lamp.visible and not lab.sun.visible, "starts under the lamp")
	lab.set_light(TerrainMaterialLab.SUN)
	expect(lab.sun.visible and not lab.lamp.visible, "sun on, lamp off")
	expect(lab.legend.text.contains("sun at 15 m"), "legend names the light and depth")
	lab.set_light(TerrainMaterialLab.SIDE)
	expect(lab.side_lamp.visible and not lab.lamp.visible and not lab.sun.visible, "side lamp alone")
	lab.set_lane(2)
	expect(lab.side_lamp.position.x < lab.camera.position.x - 5.0, "the side lamp stands off to the left of the camera")
	expect(int(TerrainMaterialLab.parse_args(PackedStringArray(["--sheet", "a.png", "--light", "side"]))["light"]) == TerrainMaterialLab.SIDE, "side sheet")
	lab.free()


func test_sheet_arguments() -> void:
	expect(String(TerrainMaterialLab.parse_args(PackedStringArray([]))["out"]) == "", "no sheet by default")
	var cfg: Dictionary = TerrainMaterialLab.parse_args(PackedStringArray(["--sheet", "a.png", "--light", "sun"]))
	expect(String(cfg["out"]) == "a.png", "sheet path")
	expect(int(cfg["light"]) == TerrainMaterialLab.SUN, "sun sheet")
	var shot: Dictionary = TerrainMaterialLab.parse_args(PackedStringArray(["--shot", "b.png", "--lane", "5", "--view", "3"]))
	expect(String(shot["shot"]) == "b.png" and String(shot["out"]) == "", "one shot, no sheet")
	expect(int(shot["lane"]) == 4 and int(shot["view"]) == 2, "lane and view are 1-based on the command line")


func test_ripple_argument_sets_the_biome_ripple_strength() -> void:
	expect_near(float(TerrainMaterialLab.parse_args(PackedStringArray([]))["ripple"]), 1.0, 0.0001, "full ripples by default")
	expect_near(float(TerrainMaterialLab.parse_args(PackedStringArray(["--ripple", "0.2", "--shot", "a.png"]))["ripple"]), 0.2, 0.0001, "--ripple")
	expect_near(float(TerrainMaterialLab.parse_args(PackedStringArray(["--ripple", "3", "--shot", "a.png"]))["ripple"]), 1.0, 0.0001, "clamped")
