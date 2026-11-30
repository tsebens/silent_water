extends TestCase
## DigitalGauge: hands and lines sit at the angles that follow from the readouts,
## scales are independent, rings fill from the centre or the start, colours are swatches.


class FakeSource:
	extends Node
	var vals: Dictionary = {}

	func readout(n: StringName) -> float:
		return float(vals.get(n, 0.0))


func _value(readout: StringName, lo: float, hi: float) -> DigitalGaugeValue:
	var v: DigitalGaugeValue = DigitalGaugeValue.new()
	v.readout = readout
	v.min_value = lo
	v.max_value = hi
	return v


func _gauge(src: FakeSource, version: int) -> DigitalGauge:
	var g: DigitalGauge = DigitalGauge.new()
	g.source_group = src.get_groups()[0]
	g.version = version
	runner.add_child(g)
	return g


func _source(vals: Dictionary) -> FakeSource:
	var src: FakeSource = FakeSource.new()
	# A group of its own: a source freed by an earlier test lingers until the frame ends.
	src.add_to_group(StringName("dg_test_source_%d" % src.get_instance_id()))
	src.vals = vals
	runner.add_child(src)
	return src


func test_value_angles() -> void:
	var v: DigitalGaugeValue = _value(&"x", 0.0, 10.0)
	v.sweep_deg = 200.0
	v.sweep_center_deg = 10.0
	expect_near(v.angle_for(0.0), -90.0, 1e-4, "start of sweep")
	expect_near(v.angle_for(5.0), 10.0, 1e-4, "centre")
	expect_near(v.angle_for(10.0), 110.0, 1e-4, "end")
	expect_near(v.angle_for(2.5), -40.0, 1e-4, "continuous, not stepped")
	expect_near(v.angle_for(99.0), 110.0, 1e-4, "clamped")


func test_version1_needs_only_a_readout() -> void:
	var src: FakeSource = _source({&"depth": 50.0})
	var g: DigitalGauge = _gauge(src, 1)
	g.value.readout = &"depth"
	g.value.max_value = 100.0
	g.refresh()
	expect_near(g.reading, 50.0, 1e-6)
	expect_near(g.angle_for(), 0.0, 1e-4, "half way is the sweep centre")
	expect(not g.has_outer_ring(), "no ring in version 1")
	g.queue_free()
	src.queue_free()


func test_independent_scales_on_one_instance() -> void:
	var src: FakeSource = _source({&"throttle": 1.0, &"speed": 1.5, &"speed_max": 4.5})
	var g: DigitalGauge = _gauge(src, 3)
	g.value = _value(&"throttle", -1.0, 1.0)
	g.value2 = _value(&"speed", 0.0, 1.0)
	g.value2.scale_readout = &"speed_max"
	g.refresh()
	var half: float = g.value.sweep_deg * 0.5
	expect_near(g.angle_for(), half, 1e-4, "throttle 1.0 at the end of the sweep")
	expect_near(g.angle2_for(), half / 3.0, 1e-4, "speed 1.5 on ±4.5 a third of the way out")
	src.vals[&"speed_max"] = 3.0
	g.refresh()
	expect_near(g.angle2_for(), half / 2.0, 1e-4, "follows the scale readout")
	expect_near(g.angle_for(), half, 1e-4, "throttle unaffected")
	g.queue_free()
	src.queue_free()


func test_rings_signed_and_unsigned() -> void:
	var g: DigitalGauge = DigitalGauge.new()
	g.ring_segments = 24
	g.version = 3
	g.value = _value(&"a", -1.0, 1.0)
	g.value2 = _value(&"b", 0.0, 1.0)
	expect_eq(g.ring_range_for(0.5), Vector2i(12, 18), "signed fills right of centre")
	expect_eq(g.ring_range_for(-0.5), Vector2i(6, 12), "signed fills left of centre")
	expect_eq(g.ring_range_for(0.0), Vector2i(12, 12), "zero is empty")
	expect_eq(g.ring2_range_for(0.5), Vector2i(0, 12), "unsigned fills from the start")
	expect_eq(g.ring2_range_for(1.0), Vector2i(0, 24), "unsigned full")
	g.free()


func test_colours_from_swatches() -> void:
	var g: DigitalGauge = DigitalGauge.new()
	var pal: Palette = Palette.main()
	expect_eq(g.hand_colour(), pal.color(&"light_readout"), "default hand")
	expect_eq(g.ring_off_colour(), pal.color(&"sub_grey_dark"), "default off")
	g.hand_swatch = &"light_warn"
	g.ring_on_swatch = &"light_ok"
	g.ring_off_swatch = &"light_alarm"
	g.line_swatch = &"light_ok"
	expect_eq(g.hand_colour(), pal.color(&"light_warn"))
	expect_eq(g.ring_on_colour(), pal.color(&"light_ok"))
	expect_eq(g.ring_off_colour(), pal.color(&"light_alarm"))
	expect_eq(g.line_colour(), pal.color(&"light_ok"))
	g.free()
