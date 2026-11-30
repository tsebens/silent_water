class_name DigitalGauge
extends MeshInstance3D
## A round digital gauge that draws itself and moves continuously. One node, like
## [MultiDisplay]: a SubViewport face on a quad of [member screen_diameter] facing +Z.
##
## [member version]:
## [br]1: a hand for [member value].
## [br]2: the hand plus a perimeter ring of lights lit in proportion to [member value2].
## [br]3: two concentric bands. The inner band has the hand ([member value]); the
## outer band a single radial line moving round it ([member value2]). Each band has
## a ring of lights on its outer rim, lit by that band's value.
##
## Each value is a [DigitalGaugeValue] naming a readout of the node in
## [member source_group] (`readout(name) -> float`). A signed ring fills from the
## centre of the sweep (left for negative, right for positive); an unsigned one from
## the start. Colours are palette swatches only.

@export var source_group: StringName = &"sub_readouts"
@export_range(1, 3) var version: int = 1
## The hand's value. Needs only a readout name.
@export var value: DigitalGaugeValue = DigitalGaugeValue.new()
## The ring (version 2) or outer line (version 3) value.
@export var value2: DigitalGaugeValue = DigitalGaugeValue.new()
@export var title: String = ""
@export var label: String = ""
@export var label2: String = ""
@export var screen_diameter: float = 0.12:
	set(v):
		screen_diameter = v
		if _quad != null:
			_quad.size = Vector2(v, v)
@export var resolution: int = 512
@export var ring_segments: int = 24
@export var face_swatch: StringName = &"info_black"
@export var rim_swatch: StringName = &"light_readout"
@export var hand_swatch: StringName = &"light_readout"
@export var line_swatch: StringName = &"light_readout"
## The ring of [member value2] (the outer ring in version 3).
@export var ring_on_swatch: StringName = &"light_readout"
@export var ring_off_swatch: StringName = &"sub_grey_dark"
## The inner band's ring in version 3.
@export var inner_ring_on_swatch: StringName = &"light_readout"
@export var inner_ring_off_swatch: StringName = &"sub_grey_dark"

## Latest readings and scale readings.
var reading: float = 0.0
var reading2: float = 0.0
var scale_reading: float = 0.0
var scale2_reading: float = 0.0

var viewport: SubViewport
var canvas: DigitalGaugeCanvas
## False while the DISPLAYS circuit is unpowered: the face goes dark.
var powered: bool = true
var _quad: QuadMesh
var _source: Node


func set_powered(on: bool) -> void:
	powered = on
	visible = on


func _ready() -> void:
	PowerSink.bind(self, PowerSystem.Circuit.DISPLAYS, set_powered)
	canvas = DigitalGaugeCanvas.new()
	canvas.gauge = self
	viewport = DisplayDraw.build_screen(self, canvas, resolution, screen_diameter)
	_quad = mesh as QuadMesh


func _process(_delta: float) -> void:
	refresh()
	if canvas != null:
		canvas.queue_redraw()


## Read every value from the source group.
func refresh() -> void:
	if _source == null or not is_instance_valid(_source):
		_source = get_tree().get_first_node_in_group(source_group) if is_inside_tree() else null
		if _source == null:
			return
	reading = _read(value)
	scale_reading = _read_scale(value)
	if version >= 2:
		reading2 = _read(value2)
		scale2_reading = _read_scale(value2)


func _read(v: DigitalGaugeValue) -> float:
	return float(_source.call(&"readout", v.readout)) if v != null and v.readout != &"" else 0.0


func _read_scale(v: DigitalGaugeValue) -> float:
	return float(_source.call(&"readout", v.scale_readout)) if v != null and v.scale_readout != &"" else 0.0


## Hand angle (degrees clockwise from up) for [param v]; the current reading by default.
func angle_for(v: float = reading) -> float:
	return value.angle_for(v, scale_reading)


## Angle of the outer line (version 3) for [param v]; the current reading by default.
func angle2_for(v: float = reading2) -> float:
	return value2.angle_for(v, scale2_reading)


## Light range (from, to) of the inner/first ring for [param v]: a signed range
## fills from the centre, an unsigned one from the start.
func ring_range_for(v: float = reading) -> Vector2i:
	return DisplayDraw.ring_range(value.ring_value_for(v, scale_reading), ring_segments, value.is_signed(scale_reading))


## Light range of the ring of [member value2] (the perimeter ring in version 2, the outer ring in version 3).
func ring2_range_for(v: float = reading2) -> Vector2i:
	return DisplayDraw.ring_range(value2.ring_value_for(v, scale2_reading), ring_segments, value2.is_signed(scale2_reading))


## True when a ring is drawn on the inner band (version 3 only).
func has_inner_ring() -> bool:
	return version >= 3


## True when a ring is drawn on the perimeter (version 2 and 3).
func has_outer_ring() -> bool:
	return version >= 2


func hand_colour() -> Color:
	return Palette.main().color(hand_swatch)


func line_colour() -> Color:
	return Palette.main().color(line_swatch)


func ring_on_colour() -> Color:
	return Palette.main().color(ring_on_swatch)


func ring_off_colour() -> Color:
	return Palette.main().color(ring_off_swatch)


func inner_ring_on_colour() -> Color:
	return Palette.main().color(inner_ring_on_swatch)


func inner_ring_off_colour() -> Color:
	return Palette.main().color(inner_ring_off_swatch)


## Canvas angle in radians for [param deg] clockwise from up.
static func canvas_angle(deg: float) -> float:
	return deg_to_rad(deg) - PI * 0.5


class DigitalGaugeCanvas:
	extends Control

	var gauge: DigitalGauge

	func _draw() -> void:
		if gauge == null:
			return
		var pal: Palette = Palette.main()
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.5 * 0.97
		DisplayDraw.draw_face(self, c, r, pal.color(gauge.face_swatch), pal.color(gauge.rim_swatch))
		if not gauge.title.is_empty():
			DisplayDraw.draw_text(self, c + Vector2(0, r * 0.55), gauge.title, int(r * 0.14), gauge.hand_colour())
		match gauge.version:
			1:
				_hand(c, r * 0.8)
			2:
				_ring(c, r * 0.92, gauge.value2, gauge.ring2_range_for(), gauge.ring_on_colour(), gauge.ring_off_colour(), r)
				_hand(c, r * 0.75)
			_:
				_ring(c, r * 0.92, gauge.value2, gauge.ring2_range_for(), gauge.ring_on_colour(), gauge.ring_off_colour(), r)
				_line(c, r * 0.68, r * 0.88)
				_ring(c, r * 0.6, gauge.value, gauge.ring_range_for(), gauge.inner_ring_on_colour(), gauge.inner_ring_off_colour(), r)
				_hand(c, r * 0.5)
		_labels(c, r)

	func _ring(c: Vector2, radius: float, v: DigitalGaugeValue, lit: Vector2i, on: Color, off: Color, r: float) -> void:
		var start: float = DigitalGauge.canvas_angle(v.start_deg())
		DisplayDraw.draw_ring(self, c, radius, r * 0.05, gauge.ring_segments, lit, on, off, start, deg_to_rad(v.sweep_deg))

	func _hand(c: Vector2, length: float) -> void:
		var a: float = DigitalGauge.canvas_angle(gauge.angle_for())
		draw_line(c, c + Vector2(cos(a), sin(a)) * length, gauge.hand_colour(), 4.0, true)
		draw_circle(c, 5.0, gauge.hand_colour())

	func _line(c: Vector2, from: float, to: float) -> void:
		var a: float = DigitalGauge.canvas_angle(gauge.angle2_for())
		var d: Vector2 = Vector2(cos(a), sin(a))
		draw_line(c + d * from, c + d * to, gauge.line_colour(), 4.0, true)

	func _labels(c: Vector2, r: float) -> void:
		var col: Color = gauge.hand_colour()
		if not gauge.label.is_empty():
			DisplayDraw.draw_text(self, c + Vector2(0, r * 0.75), gauge.label, int(r * 0.12), col)
		if not gauge.label2.is_empty():
			DisplayDraw.draw_text(self, c + Vector2(0, -r * 0.3), gauge.label2, int(r * 0.12), col)
