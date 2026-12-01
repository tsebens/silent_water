extends TestCase
## Helmet display: shown only with a suit worn and the camera rendering, O2
## follows the model's tank, warning swatches follow the warning level.

const PLAYER_SCENE: PackedScene = preload("res://src/player/player.tscn")


func test_player_scene_has_display() -> void:
	var player: Node = PLAYER_SCENE.instantiate()
	expect(player.get_node_or_null("Head/Camera3D/HelmetDisplay") is HelmetDisplay, "display in scene")
	player.free()


func test_visibility_follows_suit_and_camera() -> void:
	var player: Player = PLAYER_SCENE.instantiate() as Player
	player.name = "1"
	runner.add_child(player)
	player.set_physics_process(false)
	var disp: HelmetDisplay = player.get_node("Head/Camera3D/HelmetDisplay") as HelmetDisplay
	disp._process(0.1)
	expect(not disp.visible, "hidden with no suit")
	var suit: DiveSuit = DiveSuit.new()
	runner.add_child(suit)
	suit.set_physics_process(false)
	player.put_on(suit)
	suit.model.set_worn(true)
	player._camera.current = false
	disp._process(0.1)
	expect(not disp.visible, "hidden for a non-rendering camera")
	player._camera.current = true
	disp._process(0.1)
	expect(disp.visible, "shown while worn")
	player.take_off()
	suit.model.set_worn(false)
	disp._process(0.1)
	expect(not disp.visible, "hidden after take-off")
	suit.free()
	player.free()


func test_o2_matches_model_and_warning_swatch() -> void:
	var disp: HelmetDisplay = HelmetDisplay.new()
	var label: Label3D = Label3D.new()
	label.name = "O2"
	disp.add_child(label)
	runner.add_child(disp)
	var m: DiveSuitModel = DiveSuitModel.new()
	m.set_worn(true)
	for frac: float in [1.0, 0.7, 0.4, 0.0]:
		m.air = m.params.air_capacity_seconds * frac
		disp._apply(m)
		expect_near(disp.o2, m.air_fraction(), 0.0001, "o2 at %f" % frac)
		expect_eq(label.text, "O2 %d%%" % roundi(m.air_fraction() * 100.0), "text")
	m.air = m.params.air_capacity_seconds
	disp._apply(m)
	expect_eq(disp.warning, DiveSuitModel.WARN_NONE)
	expect_eq(disp.swatch_for(disp.warning), disp.text_swatch)
	m.air = m.params.air_capacity_seconds * m.params.low_air_fraction
	disp._apply(m)
	expect_eq(disp.warning, DiveSuitModel.WARN_LOW)
	expect_eq(disp.swatch_for(disp.warning), disp.low_swatch)
	m.air = 0.0
	disp._apply(m)
	expect_eq(disp.warning, DiveSuitModel.WARN_CRITICAL)
	expect_eq(disp.swatch_for(disp.warning), disp.critical_swatch)
	expect(label.modulate.is_equal_approx(Palette.main().color(disp.critical_swatch)), "critical colour")
	disp.free()
