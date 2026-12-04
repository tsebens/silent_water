extends TestCase
## The committed interior surface textures (assets/palette/textures/<surface>/, made by tools/interior_textures): size,
## format, seamless tiling and unit-length normals. Colour is never in them: details and roughness are greyscale.

const DIR: String = "res://assets/palette/textures/"
const SURFACES: Array[String] = [
	"hull_plate", "tread_plate", "dark_paint", "matte_panel", "vinyl", "powder_coat", "orange_paint", "default_metal",
]
const SIZE: int = 256


func _names() -> Array[String]:
	var out: Array[String] = []
	for s: String in SURFACES:
		out.append(s)
		out.append(s + "_worn")
	return out


## The surface folder a file lives in: its name up to the `_worn`/kind suffix.
func _surface_of(file: String) -> String:
	for s: String in SURFACES:
		if file.begins_with(s + "_"):
			return s
	return ""


func _load(file: String) -> Image:
	var img: Image = Image.load_from_file(DIR + _surface_of(file) + "/" + file)
	expect(img != null and not img.is_empty(), "%s loads" % file)
	return img


## Mean absolute channel difference between two lines of pixels.
func _line_diff(img: Image, a: Vector2i, b: Vector2i, step: Vector2i, count: int) -> float:
	var total: float = 0.0
	for i: int in count:
		var ca: Color = img.get_pixelv(a + step * i)
		var cb: Color = img.get_pixelv(b + step * i)
		total += (absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)) / 3.0
	return total / float(count)


## The wrap seam (last row/column against the first) must be no rougher than the interior's neighbouring lines (averaged over five).
func _expect_tiles(img: Image, label: String) -> void:
	var s: int = img.get_width()
	var wrap_x: float = _line_diff(img, Vector2i(0, 0), Vector2i(s - 1, 0), Vector2i(0, 1), s)
	var wrap_y: float = _line_diff(img, Vector2i(0, 0), Vector2i(0, s - 1), Vector2i(1, 0), s)
	var inner_x: float = 0.0
	var inner_y: float = 0.0
	for k: int in 5:
		var at: int = 10 + k * 50
		inner_x += _line_diff(img, Vector2i(at, 0), Vector2i(at + 1, 0), Vector2i(0, 1), s) / 5.0
		inner_y += _line_diff(img, Vector2i(0, at), Vector2i(0, at + 1), Vector2i(1, 0), s) / 5.0
	var tol: float = 1.5 / 255.0
	expect(wrap_x <= maxf(inner_x, 0.02) * 1.5 + tol, "%s left/right edges match (%f vs %f)" % [label, wrap_x, inner_x])
	expect(wrap_y <= maxf(inner_y, 0.02) * 1.5 + tol, "%s top/bottom edges match (%f vs %f)" % [label, wrap_y, inner_y])


func test_detail_and_roughness_size_greyscale_and_tiling() -> void:
	for n: String in _names():
		for kind: String in ["detail", "roughness"]:
			var img: Image = _load("%s_%s.png" % [n, kind])
			if img == null or img.is_empty():
				continue
			var label: String = "%s %s" % [n, kind]
			expect_eq(img.get_width(), SIZE, "%s width" % label)
			expect_eq(img.get_height(), SIZE, "%s height" % label)
			expect(img.get_format() == Image.FORMAT_L8, "%s is single-channel 8-bit" % label)
			_expect_tiles(img, label)


func test_normal_textures_size_format_unit_length_and_tiling() -> void:
	for n: String in _names():
		var img: Image = _load(n + "_normal.png")
		if img == null or img.is_empty():
			continue
		expect_eq(img.get_width(), SIZE, "%s normal width" % n)
		expect_eq(img.get_height(), SIZE, "%s normal height" % n)
		expect(img.get_format() == Image.FORMAT_RGB8, "%s normal is 8-bit RGB" % n)
		var worst: float = 0.0
		var min_z: float = 1.0
		for y: int in range(0, SIZE, 3):
			for x: int in range(0, SIZE, 3):
				var c: Color = img.get_pixel(x, y)
				var v: Vector3 = Vector3(c.r, c.g, c.b) * 2.0 - Vector3.ONE
				worst = maxf(worst, absf(v.length() - 1.0))
				min_z = minf(min_z, v.z)
		expect(worst < 0.03, "%s normals are unit length within tolerance (worst %f)" % [n, worst])
		expect(min_z > 0.0, "%s normals face out of the surface" % n)
		_expect_tiles(img, n + " normal")


func test_worn_variant_is_shinier() -> void:
	for s: String in SURFACES:
		var a: Image = _load(s + "_roughness.png")
		var b: Image = _load(s + "_worn_roughness.png")
		if a == null or b == null or a.is_empty() or b.is_empty():
			continue
		expect(_mean(b) < _mean(a), "%s worn is shinier than intact" % s)


func _mean(img: Image) -> float:
	var total: float = 0.0
	for y: int in range(0, SIZE, 4):
		for x: int in range(0, SIZE, 4):
			total += img.get_pixel(x, y).r
	return total / float(64 * 64)
