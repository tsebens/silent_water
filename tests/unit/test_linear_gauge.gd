extends TestCase
## The bar instrument: fill follows the readout, the colour band steps at the
## thresholds, and out-of-range readouts clamp.


func _gauge() -> LinearGauge:
	var g: LinearGauge = LinearGauge.new()
	runner.add_child(g)
	return g


func _bar_colour(g: LinearGauge) -> Color:
	return ((g.get_node("Bar/Fill") as MeshInstance3D).material_override as StandardMaterial3D).albedo_color


func test_fill_fraction_follows_the_readout() -> void:
	var g: LinearGauge = _gauge()
	g.min_value = 0.0
	g.max_value = 200.0
	expect_near(g.fraction_for(0.0), 0.0, 1e-6)
	expect_near(g.fraction_for(50.0), 0.25, 1e-6)
	expect_near(g.fraction_for(200.0), 1.0, 1e-6)
	g.show_fraction(0.25)
	var bar: Node3D = g.get_node("Bar") as Node3D
	expect_near(bar.scale.y, 0.25, 1e-5, "bar height is the fraction")
	g.queue_free()


func test_bar_rises_from_the_bottom_of_the_track() -> void:
	var g: LinearGauge = _gauge()
	g.show_fraction(0.5)
	var bar: Node3D = g.get_node("Bar") as Node3D
	var fill: MeshInstance3D = bar.get_node("Fill") as MeshInstance3D
	expect_near(bar.position.y, 0.0, 1e-5, "pivot on the track bottom")
	expect_near(fill.position.y - g.track_height * 0.5, 0.0, 1e-5, "fill stands on the pivot")
	expect_near((fill.position.y + g.track_height * 0.5) * bar.scale.y, g.track_height * 0.5, 1e-5, "top at half the track")
	g.queue_free()


func test_band_colour_changes_at_50_and_85_percent() -> void:
	var g: LinearGauge = _gauge()
	expect_eq(g.swatch_for(0.49), g.ok_swatch)
	expect_eq(g.swatch_for(0.5), g.ok_swatch, "50% is still ok")
	expect_eq(g.swatch_for(0.51), g.warn_swatch)
	expect_eq(g.swatch_for(0.85), g.warn_swatch, "85% is still warn")
	expect_eq(g.swatch_for(0.86), g.alarm_swatch)
	g.show_fraction(0.3)
	var ok: Color = _bar_colour(g)
	g.show_fraction(0.7)
	var warn: Color = _bar_colour(g)
	g.show_fraction(0.95)
	var alarm: Color = _bar_colour(g)
	expect(ok != warn and warn != alarm and ok != alarm, "three distinct colours")
	expect(ok.is_equal_approx(Palette.main().color(g.ok_swatch)), "ok colour from the palette")
	g.queue_free()


func test_descending_bands_put_the_alarm_at_the_low_end() -> void:
	var g: LinearGauge = _gauge()
	g.descending = true
	g.warn_at = 0.5
	g.alarm_at = 0.15
	expect_eq(g.swatch_for(1.0), g.ok_swatch)
	expect_eq(g.swatch_for(0.51), g.ok_swatch)
	expect_eq(g.swatch_for(0.5), g.warn_swatch)
	expect_eq(g.swatch_for(0.16), g.warn_swatch)
	expect_eq(g.swatch_for(0.15), g.alarm_swatch)
	expect_eq(g.swatch_for(0.0), g.alarm_swatch)
	g.queue_free()


func test_thresholds_are_exports() -> void:
	var g: LinearGauge = _gauge()
	g.warn_at = 0.2
	g.alarm_at = 0.4
	expect_eq(g.swatch_for(0.3), g.warn_swatch)
	expect_eq(g.swatch_for(0.5), g.alarm_swatch)
	g.queue_free()


func test_out_of_range_values_clamp() -> void:
	var g: LinearGauge = _gauge()
	g.min_value = 10.0
	g.max_value = 20.0
	expect_near(g.fraction_for(-5.0), 0.0, 1e-6)
	expect_near(g.fraction_for(99.0), 1.0, 1e-6)
	g.show_fraction(7.0)
	expect_near(g.shown_fraction(), 1.0, 1e-6, "over-range display clamps")
	g.show_fraction(-3.0)
	expect_near(g.shown_fraction(), 0.0, 1e-6)
	g.queue_free()


func test_marks_orange_low_red_high() -> void:
	var g: LinearGauge = _gauge()
	var r: Array[Dictionary] = g.resolve_marks([8.0, 3.0] as Array[float])
	expect_eq(r.size(), 2)
	expect_eq(r[0]["swatch"], &"gauge_mark_orange")
	expect_near(float(r[0]["value"]), 3.0, 0.0001)
	expect_eq(r[1]["swatch"], &"gauge_mark_red")


func test_equal_marks_merge_into_one_red_line() -> void:
	var g: LinearGauge = _gauge()
	var r: Array[Dictionary] = g.resolve_marks([5.0, 5.001] as Array[float])
	expect_eq(r.size(), 1)
	expect_eq(r[0]["swatch"], &"gauge_mark_red")


func test_no_marks_by_default() -> void:
	var g: LinearGauge = _gauge()
	expect(g.marks.is_empty() and g.mark_readouts.is_empty() and g.max_readout == &"", "unchanged")
	expect_eq(g.get_children().filter(func(n: Node) -> bool: return n.name == &"Mark").size(), 0)


func test_bilge_gauge_fractions_with_floodable_max() -> void:
	var m: SubPhysicsModel = SubPhysicsModel.new()
	var g: LinearGauge = _gauge()
	g.max_value = m.floodable_volume_t()
	expect_near(g.fraction_for(0.0), 0.0, 0.0001, "dry")
	expect_near(g.fraction_for(m.neutral_bilge_t()), m.neutral_bilge_t() / g.max_value, 0.0001, "neutral")
	expect_near(g.fraction_for(m.max_surfaceable_bilge_t()), m.max_surfaceable_bilge_t() / g.max_value, 0.0001, "limit")
	expect_near(g.fraction_for(g.max_value), 1.0, 0.0001, "flooded")
	expect(g.fraction_for(m.neutral_bilge_t()) < 1.0, "neutral is below full")


func test_swatches_exist_in_the_palette() -> void:
	var pal: Palette = Palette.main()
	expect(pal.light.has(&"gauge_mark_orange") and pal.light.has(&"gauge_mark_red"), "mark swatches")
