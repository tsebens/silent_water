class_name TestSurface
extends RefCounted
## Generates one small test [RoleSurface]: a grid detail map, a bumpy normal map and a dot mask. Deterministic, no
## randomness. No families yet (M28 later arcs).

const SIZE: int = 64
const GRID: int = 16
const DOT_SPACING: int = 16
const DOT_RADIUS: float = 5.0


static func detail_image() -> Image:
	var img: Image = Image.create(SIZE, SIZE, false, Image.FORMAT_L8)
	for y: int in SIZE:
		for x: int in SIZE:
			var line: bool = x % GRID == 0 or y % GRID == 0
			var v: float = 0.6 if line else 1.0
			img.set_pixel(x, y, Color(v, v, v))
	return img


## Tangent-space normals of a height field of cosine bumps (one per grid cell).
static func normal_image() -> Image:
	var img: Image = Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var k: float = TAU / float(GRID)
	for y: int in SIZE:
		for x: int in SIZE:
			var dx: float = -sin(x * k) * k * 0.25
			var dy: float = -sin(y * k) * k * 0.25
			var n: Vector3 = Vector3(-dx, -dy, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	return img


static func mask_image() -> Image:
	var img: Image = Image.create(SIZE, SIZE, false, Image.FORMAT_L8)
	var half: float = DOT_SPACING * 0.5
	for y: int in SIZE:
		for x: int in SIZE:
			var cx: float = (x % DOT_SPACING) - half + 0.5
			var cy: float = (y % DOT_SPACING) - half + 0.5
			var v: float = 1.0 if cx * cx + cy * cy <= DOT_RADIUS * DOT_RADIUS else 0.0
			img.set_pixel(x, y, Color(v, v, v))
	return img


static func make() -> RoleSurface:
	var s: RoleSurface = RoleSurface.new()
	s.detail = _tex(detail_image())
	s.normal = _tex(normal_image())
	s.roughness = _tex(detail_image())
	s.mask = _tex(mask_image())
	s.tiling = 0.5
	return s


static func _tex(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
