extends TestCase
## DisplayDraw ring maths: unsigned and signed fill.


func test_unsigned_lit_count() -> void:
	expect_eq(DisplayDraw.ring_lit(0.0, 10), 0)
	expect_eq(DisplayDraw.ring_lit(0.5, 10), 5)
	expect_eq(DisplayDraw.ring_lit(1.0, 10), 10)
	expect_eq(DisplayDraw.ring_lit(2.0, 10), 10, "clamped")
	expect_eq(DisplayDraw.ring_lit(-1.0, 10), 0, "clamped")
	expect_eq(DisplayDraw.ring_lit(0.5, 0), 0, "no segments")


func test_unsigned_fills_from_start() -> void:
	var r: Vector2i = DisplayDraw.ring_range(0.3, 10, false)
	expect_eq(r, Vector2i(0, 3))
	expect(DisplayDraw.in_range(0, r) and DisplayDraw.in_range(2, r))
	expect(not DisplayDraw.in_range(3, r))


func test_signed_positive_fills_right_of_centre() -> void:
	var r: Vector2i = DisplayDraw.ring_range(0.4, 10, true)
	expect_eq(r, Vector2i(5, 7))
	expect_eq(DisplayDraw.ring_range(1.0, 10, true), Vector2i(5, 10))


func test_signed_negative_fills_left_of_centre() -> void:
	var r: Vector2i = DisplayDraw.ring_range(-0.4, 10, true)
	expect_eq(r, Vector2i(3, 5))
	expect_eq(DisplayDraw.ring_range(-1.0, 10, true), Vector2i(0, 5))


func test_signed_zero_lights_nothing() -> void:
	var r: Vector2i = DisplayDraw.ring_range(0.0, 10, true)
	expect_eq(r.x, r.y)
	expect_eq(DisplayDraw.ring_range(5.0, 10, true), Vector2i(5, 10), "clamped")
