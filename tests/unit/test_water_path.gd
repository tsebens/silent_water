extends TestCase
## Segment length and scatter colour of the water pass; the functions mirror water_path.gdshader.

const HALF: Vector3 = Vector3(2.0, 2.0, 5.0)
## Sub at the origin of the world, the waterline 1 m below it.
const SURFACE_Y: float = -1.0


func _len(cam: Vector3, frag: Vector3, origin: Vector3 = Vector3.ZERO) -> float:
	return WaterPath.water_length(cam, frag, Basis.IDENTITY, origin, SURFACE_Y, Vector3.ZERO, HALF)


func test_camera_above_the_waterline_looking_down_starts_at_the_waterline() -> void:
	# Camera 10 m up, 11 m above the waterline... looking straight down 30 m: only the part below the line counts.
	var origin: Vector3 = Vector3(0, 20, 0)
	var l: float = _len(Vector3(10, 0, 0), Vector3(10, -30, 0), origin)
	# camera world y 20, waterline -1, fragment world y -10: water from -1 to -10.
	expect_near(l, 9.0, 0.001)


func test_camera_below_the_waterline_starts_at_the_camera() -> void:
	var origin: Vector3 = Vector3(0, -30, 0)
	expect_near(_len(Vector3(10, 0, 0), Vector3(10, -12, 0), origin), 12.0, 0.001)
	expect_near(_len(Vector3(10, 0, 0), Vector3(40, 0, 0), origin), 30.0, 0.001)


func test_hull_part_is_excluded() -> void:
	var origin: Vector3 = Vector3(0, -30, 0)
	# From the centre of the hull out along +x: 2 m of hull, then 20 m of water.
	expect_near(_len(Vector3.ZERO, Vector3(22, 0, 0), origin), 20.0, 0.001)
	# A cabin pixel (the fragment inside the hull): no water at all.
	expect_near(_len(Vector3(0, 0, 4), Vector3(1, 0, -2), origin), 0.0, 0.001)
	# Looking across the hull from outside: only the two outer legs count.
	expect_near(_len(Vector3(-12, 0, 0), Vector3(12, 0, 0), origin), 20.0, 0.001)


func test_fragment_above_the_waterline_has_no_water() -> void:
	var origin: Vector3 = Vector3(0, 20, 0)
	expect_near(_len(Vector3(10, 0, 0), Vector3(40, 5, 0), origin), 0.0, 0.001)
	# A camera above looking up at the sky is in air all the way.
	expect_near(_len(Vector3(10, 0, 0), Vector3(10, 2000, 0), origin), 0.0, 0.001)


func test_scatter_colour_follows_the_preset_light() -> void:
	var day: Color = WaterPath.scatter_color(SurfaceLighting.DAY, 20.0)
	var night: Color = WaterPath.scatter_color(SurfaceLighting.NIGHT, 20.0)
	expect(night.get_luminance() < day.get_luminance(), "night water is darker")
	var ratio: float = night.get_luminance() / day.get_luminance()
	var d: LightPreset = SurfaceLighting.DAY
	var n: LightPreset = SurfaceLighting.NIGHT
	var energy: float = (n.sun_energy + n.ambient_energy) / (d.sun_energy + d.ambient_energy)
	var tint: float = n.light_color.get_luminance() / d.light_color.get_luminance()
	expect(absf(ratio - energy * tint) < energy * tint * 0.35, "night/day ratio %f is about the light ratio %f" % [ratio, energy * tint])
	var surface: Color = WaterPath.scatter_color(d, 0.0)
	var expected: Color = OceanSurface.water_color() * d.light_color
	expect(absf(surface.r - expected.r) < 0.02 and absf(surface.b - expected.b) < 0.02, "day at the surface is the water colour")


func test_scatter_is_black_at_200_m() -> void:
	for p: LightPreset in [SurfaceLighting.DAY, SurfaceLighting.NIGHT]:
		var c: Color = WaterPath.scatter_color(p, 200.0)
		expect(c.r == 0.0 and c.g == 0.0 and c.b == 0.0, "%s water is black at 200 m" % p.preset_name)


func test_sky_seen_dims_with_camera_depth() -> void:
	var sky: Color = Color(0.3, 0.6, 0.75)
	expect(WaterPath.sky_seen(sky, 0.0) == sky, "unchanged at the surface")
	expect(WaterPath.sky_seen(sky, -5.0) == sky, "unchanged above the waterline")
	expect(_luma(WaterPath.sky_seen(sky, 10.0)) > _luma(WaterPath.sky_seen(sky, 50.0)), "darker with depth")
	for d: float in [100.0, 200.0, 300.0]:
		var l: float = _luma(WaterPath.sky_seen(sky, d))
		expect(l < 0.1, "dark looking up from %.0f m (%f)" % [d, l])
	expect(_luma(WaterPath.sky_seen(sky, 200.0)) == 0.0, "black at 200 m")


func _luma(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
