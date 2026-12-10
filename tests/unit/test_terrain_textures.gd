extends TestCase
## The committed terrain layer textures (assets/palette/textures/, made by tools/terrain_textures): size, seamless tiling
## and unit-length normals. Colour is never in them: details are greyscale.

const DIR: String = "res://assets/palette/textures/"
const LAYERS: Array[String] = ["mud", "sand", "gravel", "rock", "cliff_rock"]
const SIZE: int = 256
## Soft layers (built in metres by tools/terrain_textures/soft_ground.py) are finer and carry a roughness map.
const SOFT_LAYERS: Array[String] = ["mud", "sand", "gravel"]
const SOFT_SIZE: int = 1024
const MACRO_SIZE: int = 512


func _load(file: String) -> Image:
	var img: Image = Image.load_from_file(DIR + file.get_basename().trim_suffix("_detail").trim_suffix("_normal").trim_suffix("_roughness") + "/" + file)
	expect(img != null and not img.is_empty(), "%s loads" % file)
	return img


func _size(layer: String) -> int:
	return SOFT_SIZE if SOFT_LAYERS.has(layer) else SIZE


func test_soft_layers_have_a_tiling_roughness_map() -> void:
	for layer: String in SOFT_LAYERS:
		var img: Image = _load(layer + "_roughness.png")
		if img == null or img.is_empty():
			continue
		expect_eq(img.get_width(), SOFT_SIZE, "%s roughness width" % layer)
		_expect_tiles(img, layer + " roughness")


## Mean absolute channel difference between two lines of pixels.
func _line_diff(img: Image, a: Vector2i, b: Vector2i, step: Vector2i, count: int) -> float:
	var total: float = 0.0
	for i: int in count:
		var ca: Color = img.get_pixelv(a + step * i)
		var cb: Color = img.get_pixelv(b + step * i)
		total += (absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)) / 3.0
	return total / float(count)


## The wrap seam (last row/column against the first) must be no rougher than the interior's neighbouring lines.
func _expect_tiles(img: Image, label: String) -> void:
	var s: int = img.get_width()
	var wrap_x: float = _line_diff(img, Vector2i(0, 0), Vector2i(s - 1, 0), Vector2i(0, 1), s)
	var wrap_y: float = _line_diff(img, Vector2i(0, 0), Vector2i(0, s - 1), Vector2i(1, 0), s)
	var inner_x: float = _line_diff(img, Vector2i(10, 0), Vector2i(11, 0), Vector2i(0, 1), s)
	var inner_y: float = _line_diff(img, Vector2i(0, 10), Vector2i(0, 11), Vector2i(1, 0), s)
	var tol: float = 1.5 / 255.0
	expect(wrap_x <= maxf(inner_x, 0.02) * 1.5 + tol, "%s left/right edges match (%f vs %f)" % [label, wrap_x, inner_x])
	expect(wrap_y <= maxf(inner_y, 0.02) * 1.5 + tol, "%s top/bottom edges match (%f vs %f)" % [label, wrap_y, inner_y])


func test_detail_textures_size_greyscale_and_tiling() -> void:
	for layer: String in LAYERS:
		var img: Image = _load(layer + "_detail.png")
		if img == null or img.is_empty():
			continue
		expect_eq(img.get_width(), _size(layer), "%s detail width" % layer)
		expect_eq(img.get_height(), _size(layer), "%s detail height" % layer)
		var c: Color = img.get_pixel(37, 91)
		expect(is_equal_approx(c.r, c.g) and is_equal_approx(c.g, c.b), "%s detail is greyscale" % layer)
		_expect_tiles(img, layer + " detail")


func test_normal_textures_size_unit_length_and_tiling() -> void:
	for layer: String in LAYERS:
		var img: Image = _load(layer + "_normal.png")
		if img == null or img.is_empty():
			continue
		expect_eq(img.get_width(), _size(layer), "%s normal width" % layer)
		expect_eq(img.get_height(), _size(layer), "%s normal height" % layer)
		var worst: float = 0.0
		var min_z: float = 1.0
		for y: int in range(0, SIZE, 3):
			for x: int in range(0, SIZE, 3):
				var c: Color = img.get_pixel(x, y)
				var n: Vector3 = Vector3(c.r, c.g, c.b) * 2.0 - Vector3.ONE
				worst = maxf(worst, absf(n.length() - 1.0))
				min_z = minf(min_z, n.z)
		expect(worst < 0.03, "%s normals are unit length within tolerance (worst %f)" % [layer, worst])
		expect(min_z > 0.0, "%s normals face out of the surface" % layer)
		_expect_tiles(img, layer + " normal")


## Sand and mud are calm layers: their mean normal tilt must stay low so they neither stripe nor shimmer at distance.
## (Before the soften arc the values were about 0.41 mud, 0.56 sand.)
func test_sand_and_mud_normals_are_soft() -> void:
	for layer: String in ["sand", "mud"]:
		var img: Image = _load(layer + "_normal.png")
		if img == null or img.is_empty():
			continue
		var total: float = 0.0
		var count: int = 0
		for y: int in range(0, SIZE, 2):
			for x: int in range(0, SIZE, 2):
				var c: Color = img.get_pixel(x, y)
				total += Vector2(c.r * 2.0 - 1.0, c.g * 2.0 - 1.0).length()
				count += 1
		var mean_tilt: float = total / float(count)
		expect(mean_tilt < 0.3, "%s normals' mean tilt is below 0.3 (%f)" % [layer, mean_tilt])


func test_macro_variation_size_and_tiling() -> void:
	var img: Image = _load("macro_variation.png")
	if img == null or img.is_empty():
		return
	expect_eq(img.get_width(), MACRO_SIZE, "macro width")
	expect_eq(img.get_height(), MACRO_SIZE, "macro height")
	_expect_tiles(img, "macro")
