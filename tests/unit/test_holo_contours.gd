extends TestCase
## The hologram's contour maths (src/map/holo_contours.gd; holo.gdshader mirrors it).

const MAJOR: float = 25.0
const MINOR: float = 5.0
## Pixels between minor lines when nothing is crowded.
const ROOMY: float = 50.0


func _major(h: float) -> float:
	return HoloContours.major_coverage(h, MAJOR)


func _minor(h: float, px: float = ROOMY) -> float:
	return HoloContours.minor_coverage(h, MAJOR, MINOR, px)


func test_major_lines_sit_on_multiples_of_the_major_interval() -> void:
	expect_near(_major(0.0), 1.0, 0.001, "0 m")
	expect_near(_major(25.0), 1.0, 0.001, "25 m")
	expect_near(_major(5.0), 0.0, 0.001, "5 m")
	expect_near(_major(27.0), 0.0, 0.001, "27 m is off the line")
	expect_near(_major(-25.0), 1.0, 0.001, "negative heights too")


func test_minor_lines_sit_on_multiples_of_the_minor_interval() -> void:
	expect_near(_minor(5.0), 1.0, 0.001, "5 m")
	expect_near(_minor(10.0), 1.0, 0.001, "10 m")
	expect_near(_minor(27.0), 0.0, 0.001, "27 m is off the line")
	expect_near(_minor(7.5), 0.0, 0.001, "between minors")


func test_minor_is_suppressed_where_a_major_is() -> void:
	expect_near(_minor(0.0), 0.0, 0.001, "0 m")
	expect_near(_minor(25.0), 0.0, 0.001, "25 m")
	expect(_minor(5.0) > 0.99, "a minor away from a major is fully there")


func test_minor_weight_and_strength_are_half_of_major() -> void:
	expect_near(HoloContours.MINOR_WEIGHT, 0.5, 0.0001, "weight constant")
	# Strength: a lone minor line adds half what a lone major line adds.
	var strength: float = 0.9
	var on_major: float = HoloContours.contour(25.0, MAJOR, MINOR, strength, ROOMY)
	var on_minor: float = HoloContours.contour(5.0, MAJOR, MINOR, strength, ROOMY)
	expect_near(on_major, strength, 0.001, "major strength")
	expect_near(on_minor, strength * 0.5, 0.001, "minor strength")
	# Thickness: at a distance of half the minor half-width a minor line covers
	# what a major line covers at that distance over half its width, i.e. the
	# minor reaches only half as far from its centre.
	var major_reach: float = HoloContours.MAJOR_WIDTH_FRAC * MAJOR
	var minor_reach: float = major_reach * HoloContours.MINOR_WEIGHT
	expect(HoloContours.minor_coverage(5.0 + minor_reach * 0.99, MAJOR, MINOR, ROOMY) > 0.0, "inside the minor reach")
	expect_near(HoloContours.minor_coverage(5.0 + minor_reach * 1.01, MAJOR, MINOR, ROOMY), 0.0, 0.0001, "beyond the minor reach")
	expect(_major(25.0 + minor_reach * 1.01) > 0.0, "a major still draws there")


func test_fade_engages_below_the_pixel_threshold_and_is_off_above_it() -> void:
	expect_near(HoloContours.pixel_fade(HoloContours.FADE_PIXELS), 1.0, 0.0001, "at the threshold")
	expect_near(HoloContours.pixel_fade(40.0), 1.0, 0.0001, "far above")
	expect(HoloContours.pixel_fade(1.5) < 1.0 and HoloContours.pixel_fade(1.5) > 0.0, "fading between")
	expect_near(HoloContours.pixel_fade(0.5), 0.0, 0.0001, "crowded lines are gone")
	expect_near(_minor(5.0, 1.0), 0.0, 0.0001, "a minor line 1 px from the next is not drawn")
	expect_near(_minor(5.0, 3.0), 1.0, 0.0001, "3 px apart is full")


func test_the_shader_carries_the_same_constants() -> void:
	var src: String = FileAccess.get_file_as_string("res://src/map/holo.gdshader")
	for c: Array in [["MAJOR_WIDTH_FRAC", HoloContours.MAJOR_WIDTH_FRAC], ["MINOR_WEIGHT", HoloContours.MINOR_WEIGHT], ["FADE_PIXELS", HoloContours.FADE_PIXELS]]:
		var line: String = "const float %s = %s;" % [c[0], str(c[1])]
		expect(src.contains(line), "shader has %s" % line)


func test_stipple_points_sit_on_an_even_world_grid() -> void:
	var sp: float = 20.0
	var px: float = 1.0  # 20 px between points
	for cell: Vector2 in [Vector2(0, 0), Vector2(3, -2), Vector2(-7, 5)]:
		var centre: Vector2 = (cell + Vector2(0.5, 0.5)) * sp
		expect_near(HoloContours.stipple_coverage(centre, true, sp, 1.0, px), 1.0, 0.001, "point at %s" % cell)
		expect_near(HoloContours.stipple_coverage(centre + Vector2(sp * 0.5, 0.0), true, sp, 1.0, px), 0.0, 0.001, "gap between points at %s" % cell)
	# Spacing: the next point along x is exactly one spacing away.
	expect_near(HoloContours.stipple_coverage(Vector2(0.5 * sp + sp, 0.5 * sp), true, sp, 1.0, px), 1.0, 0.001, "one spacing along x")
	expect_near(HoloContours.stipple_coverage(Vector2(0.5 * sp, 0.5 * sp + sp), true, sp, 1.0, px), 1.0, 0.001, "one spacing along z")


func test_stipple_is_zero_when_off_or_without_strength() -> void:
	var centre: Vector2 = Vector2(10.0, 10.0)
	expect_near(HoloContours.stipple_coverage(centre, false, 20.0, 1.0, 1.0), 0.0, 0.0001, "off")
	expect_near(HoloContours.stipple_coverage(centre, true, 20.0, 0.0, 1.0), 0.0, 0.0001, "zero strength")
	expect_near(HoloContours.stipple_coverage(centre, true, 0.0, 1.0, 1.0), 0.0, 0.0001, "zero spacing")
	expect_near(HoloContours.stipple_coverage(centre, true, 20.0, 0.5, 1.0), 0.5, 0.001, "strength scales it")


func test_stipple_thins_when_points_crowd_on_screen() -> void:
	var centre: Vector2 = Vector2(10.0, 10.0)  # a point centre for spacing 20
	expect_near(HoloContours.stipple_coverage(centre, true, 20.0, 1.0, 20.0 / HoloContours.STIPPLE_FADE_PIXELS), 1.0, 0.001, "at the threshold")
	var mid: float = HoloContours.stipple_coverage(centre, true, 20.0, 1.0, 20.0 / 4.5)
	expect(mid > 0.0 and mid < 1.0, "fading between (%s)" % mid)
	expect_near(HoloContours.stipple_coverage(centre, true, 20.0, 1.0, 20.0 / 2.0), 0.0, 0.0001, "2 px apart is gone")


func test_the_shader_carries_the_stipple_constants() -> void:
	var src: String = FileAccess.get_file_as_string("res://src/map/holo.gdshader")
	for c: Array in [["STIPPLE_RADIUS_FRAC", HoloContours.STIPPLE_RADIUS_FRAC], ["STIPPLE_MIN_RADIUS_PX", HoloContours.STIPPLE_MIN_RADIUS_PX], ["STIPPLE_FADE_PIXELS", HoloContours.STIPPLE_FADE_PIXELS], ["BASE_TOLERANCE_FRAC", HoloContours.BASE_TOLERANCE_FRAC]]:
		var line: String = "const float %s = %s;" % [c[0], str(c[1])]
		expect(src.contains(line), "shader has %s" % line)


func test_stipple_covers_the_lowest_level() -> void:
	# A flat plane at the clip base: h is 0, give or take float error from the transform.
	var sp: float = 25.0
	var px: float = 1.0
	var clip_h: float = 0.6
	var centre: Vector2 = Vector2(0.5 * sp, 0.5 * sp)
	for h: float in [0.0, -1e-6, 1e-6]:
		expect(HoloContours.above_base(h, clip_h), "h %s on the base is kept" % h)
		expect(HoloContours.stipple_coverage(centre, true, sp, 0.5, px) > 0.0, "stipple draws on the lowest level, h %s" % h)


func test_base_clip_tolerance_edge() -> void:
	var clip_h: float = 0.6
	expect(HoloContours.above_base(-0.5 * HoloContours.BASE_TOLERANCE_FRAC * clip_h, clip_h), "a hair below the base still draws")
	expect(not HoloContours.above_base(-0.05 * clip_h, clip_h), "clearly below the base does not")
