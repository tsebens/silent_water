@tool
class_name StationLabSiteView
extends Control
## One trial in the Station Lab, top-down: the terrain slice, the site circle, the structures (filled on a pad and
## slab, outlined and cross-hatched on stilts, a cantilever's overhang dashed), each dock's approach, and the tunnels
## as routed (solid when required, dashed when optional, a ring at each shaft; a link left unrouted is a red dashed
## line between its nearest sockets). A caption gives the seed and the
## rung, or why the trial stopped. World x runs right and z down.

const CAPTION_H: float = 34.0

var trial: StationTrial
var drawing: StationLabDrawing
var _ground: ImageTexture


func _init() -> void:
	custom_minimum_size = Vector2(320, 320 + CAPTION_H)
	clip_contents = true


## Shows [param t], drawn with [param library] and [param siting]. Null clears the view.
func show_trial(t: StationTrial, library: StructureLibrary, siting: SitingRules) -> void:
	trial = t
	drawing = StationLabDrawing.of(t, library, siting) if t != null else null
	_ground = null
	if drawing != null and t != null:
		var img: Image = drawing.ground_image(t.terrain)
		if img != null:
			_ground = ImageTexture.create_from_image(img)
	queue_redraw()


func _draw() -> void:
	var pal: Palette = Palette.main()
	var font: Font = get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, size), pal.color(&"env_abyss"))
	var area: Rect2 = Rect2(Vector2(0, CAPTION_H), size - Vector2(0, CAPTION_H))
	if trial == null:
		_caption(font, pal, "no trial", "")
		return
	if drawing == null or drawing.bounds.size == Vector2.ZERO:
		var why: String = trial.summary().trim_prefix("seed %d: " % trial.seed_value)
		_caption(font, pal, "seed %d" % trial.seed_value, why)
		return
	var scale: float = minf(area.size.x / drawing.bounds.size.x, area.size.y / drawing.bounds.size.y)
	var origin: Vector2 = area.position + (area.size - drawing.bounds.size * scale) * 0.5
	var to_screen: Callable = func(p: Vector2) -> Vector2: return origin + (p - drawing.bounds.position) * scale
	if _ground != null:
		draw_texture_rect(_ground, Rect2(origin, drawing.bounds.size * scale), false)
	draw_arc(to_screen.call(drawing.site_centre), drawing.site_radius * scale, 0.0, TAU, 96,
		Color(pal.color(&"sub_aluminium"), 0.6), 1.0, true)
	for r: Rect2 in drawing.approaches:
		_dashed_rect(_screen_rect(r, origin, scale), Color(pal.color(StationLabDrawing.APPROACH_SWATCH), 0.9), 1.5)
	for k: StationLabDrawing.Link in drawing.links:
		var c: Color = pal.color(StationLabDrawing.LINK_SWATCH) if k.routed else pal.color(&"light_alarm")
		for i: int in range(k.points.size() - 1):
			var a: Vector2 = to_screen.call(k.points[i])
			var b: Vector2 = to_screen.call(k.points[i + 1])
			if k.required and k.routed:
				draw_line(a, b, c, 2.0, true)
			else:
				draw_dashed_line(a, b, c, 1.5, 5.0)
		for p: Vector2 in k.shafts:
			draw_arc(to_screen.call(p), 3.0, 0.0, TAU, 16, c, 1.5, true)
	for sh: StationLabDrawing.Shape in drawing.shapes:
		var c: Color = pal.color(StationLabDrawing.kind_swatch(sh.kind))
		var r: Rect2 = _screen_rect(sh.rect, origin, scale)
		if sh.overhang.size != Vector2.ZERO:
			var o: Rect2 = _screen_rect(sh.overhang, origin, scale)
			draw_rect(o, Color(c, 0.25))
			_dashed_rect(o, c, 1.5)
		if sh.pad:
			draw_rect(r, Color(c, 0.8))
		else:
			draw_rect(r, Color(c, 0.25))
			_hatch(r, Color(c, 0.9))
		draw_rect(r, c, false, 2.0)
		var label: String = "%s %.0f m" % [sh.slot, sh.base_y]
		var at: Vector2 = r.position + Vector2(0, -4)
		draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, pal.color(&"info_black"))
		draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, c)
	var rung: int = trial.rung()
	_caption(font, pal, "seed %d · rung %d (%s)" % [trial.seed_value, rung, StationSiter.RUNG_NAMES[rung]],
		"%d structures · ground %.0f to %.0f m · siting %d ms" % [drawing.shapes.size(), drawing.ground_lo,
			drawing.ground_hi, trial.siting_ms])


func _caption(font: Font, pal: Palette, title: String, line: String) -> void:
	draw_string(font, Vector2(6, 15), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 12, 13, pal.color(&"floor_sand"))
	draw_multiline_string(font, Vector2(6, 29), line, HORIZONTAL_ALIGNMENT_LEFT, size.x - 12, 11, -1,
		pal.color(&"floor_rock_light").lerp(pal.color(&"floor_sand"), 0.5))


func _screen_rect(r: Rect2, origin: Vector2, scale: float) -> Rect2:
	return Rect2(origin + (r.position - drawing.bounds.position) * scale, r.size * scale)


func _dashed_rect(r: Rect2, c: Color, width: float) -> void:
	var corners: PackedVector2Array = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end,
		Vector2(r.position.x, r.end.y)])
	for k: int in range(4):
		draw_dashed_line(corners[k], corners[(k + 1) % 4], c, width, 4.0)


## Diagonal hatching across [param r]: the mark of a structure on stilts.
func _hatch(r: Rect2, c: Color) -> void:
	var step: float = 6.0
	var d: float = 0.0
	while d < r.size.x + r.size.y:
		var a: Vector2 = r.position + Vector2(minf(d, r.size.x), maxf(0.0, d - r.size.x))
		var b: Vector2 = r.position + Vector2(maxf(0.0, d - r.size.y), minf(d, r.size.y))
		draw_line(a, b, c, 1.0)
		d += step
