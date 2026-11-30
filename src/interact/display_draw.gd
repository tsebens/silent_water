class_name DisplayDraw
extends RefCounted
## Drawing shared by the round screens ([MultiDisplay] and any other face drawn
## on a SubViewport): the segmented ring of lights, centred text, the
## SubViewport-to-quad screen surface, and the face and rim.
##
## Everything is static. The [method draw_*] helpers take the [CanvasItem] being
## drawn and must be called from its `_draw`.


## Segments lit for the 0..1 value [param v] of an unsigned ring of [param n].
static func ring_lit(v: float, n: int) -> int:
	if n <= 0:
		return 0
	return clampi(roundi(clampf(v, 0.0, 1.0) * n), 0, n)


## Lit segments as a half-open index range (from, to) for a ring of [param n]
## segments. Unsigned: [param v] in 0..1 fills from segment 0. Signed: [param v] in
## -1..1 fills from the centre of the sweep (segment n/2) outward, toward lower
## indices (the left) for negative and higher indices (the right) for positive.
static func ring_range(v: float, n: int, signed: bool) -> Vector2i:
	if n <= 0:
		return Vector2i.ZERO
	if not signed:
		return Vector2i(0, ring_lit(v, n))
	var centre: int = n / 2
	var a: float = clampf(absf(v), 0.0, 1.0)
	if v >= 0.0:
		return Vector2i(centre, centre + roundi(a * float(n - centre)))
	return Vector2i(centre - roundi(a * float(centre)), centre)


## True when segment [param k] lies inside [param r] (from `ring_range`).
static func in_range(k: int, r: Vector2i) -> bool:
	return k >= r.x and k < r.y


## Draw [param n] segments on a circle of [param radius] about [param c], starting
## at [param start] (rad) and spanning [param sweep]. Segments inside [param lit]
## use [param on], the rest [param off].
static func draw_ring(ci: CanvasItem, c: Vector2, radius: float, width: float, n: int,
		lit: Vector2i, on: Color, off: Color, start: float = -PI * 0.5, sweep: float = TAU) -> void:
	if n <= 0:
		return
	var step: float = sweep / float(n)
	for k: int in range(n):
		var a0: float = start + step * float(k) + step * 0.12
		ci.draw_arc(c, radius, a0, a0 + step * 0.76, 6, on if in_range(k, lit) else off, width, true)


## Draw [param s] horizontally centred on [param pos] (the baseline is at pos.y).
static func draw_text(ci: CanvasItem, pos: Vector2, s: String, px: int, col: Color) -> void:
	var f: Font = ThemeDB.fallback_font
	var w: float = f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	ci.draw_string(f, pos - Vector2(w * 0.5, 0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


## Draw the round face and rim of [param radius] about [param c].
static func draw_face(ci: CanvasItem, c: Vector2, radius: float, face: Color, rim: Color) -> void:
	ci.draw_circle(c, radius, face)
	ci.draw_arc(c, radius, 0.0, TAU, 64, rim, 3.0, true)


## Make [param host] a quad of [param diameter] showing a new SubViewport of
## [param resolution] squared that holds [param canvas]. Returns the viewport.
static func build_screen(host: MeshInstance3D, canvas: Control, resolution: int, diameter: float) -> SubViewport:
	var viewport: SubViewport = SubViewport.new()
	viewport.name = "Viewport"
	viewport.size = Vector2i(resolution, resolution)
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(viewport)
	canvas.name = "Canvas"
	canvas.size = Vector2(resolution, resolution)
	viewport.add_child(canvas)
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(diameter, diameter)
	host.mesh = quad
	host.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = viewport.get_texture()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	host.material_override = mat
	return viewport
