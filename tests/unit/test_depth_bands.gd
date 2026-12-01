extends TestCase
## DepthBands: band of a depth at and around each boundary, the dark band following the deepest ground,
## and contiguous ranges covering 0 to the floor.

const PATH: String = "res://assets/biota/depth_bands.tres"


func _bands() -> DepthBands:
	return load(PATH) as DepthBands


func test_band_of_around_boundaries() -> void:
	var b: DepthBands = _bands()
	expect(b != null, "resource loads")
	expect_eq(b.band_of(0.0), &"sunlit")
	expect_eq(b.band_of(29.9), &"sunlit")
	expect_eq(b.band_of(30.0), &"twilight")
	expect_eq(b.band_of(99.9), &"twilight")
	expect_eq(b.band_of(100.0), &"dim")
	expect_eq(b.band_of(299.9), &"dim")
	expect_eq(b.band_of(300.0), &"dark")
	expect_eq(b.band_of(620.0), &"dark")


func test_dark_band_follows_deepest_ground() -> void:
	var b: DepthBands = _bands()
	expect_eq(b.range_of(&"dark", 620.0), Vector2(300.0, 620.0))
	expect_eq(b.range_of(&"dark", 500.0), Vector2(300.0, 500.0))
	expect_eq(b.range_of(&"unknown", 500.0), Vector2(-1.0, -1.0))


func test_ranges_contiguous_and_cover_to_floor() -> void:
	var b: DepthBands = _bands()
	var floor_m: float = 480.0
	var prev_bottom: float = 0.0
	for n: StringName in b.names:
		var r: Vector2 = b.range_of(n, floor_m)
		expect_near(r.x, prev_bottom, 0.0001, "%s starts where the last ended" % n)
		expect(r.y > r.x, "%s has depth" % n)
		prev_bottom = r.y
	expect_near(prev_bottom, floor_m)
