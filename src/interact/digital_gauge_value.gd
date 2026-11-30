class_name DigitalGaugeValue
extends Resource
## One value shown on a [DigitalGauge]: which readout feeds it, its limits and
## the sweep it moves through. All the maths from a reading to a fraction or an
## angle is here, so it can be tested without drawing.
##
## Angles are degrees clockwise from straight up. The sweep is [member sweep_deg]
## wide and centred on [member sweep_center_deg].

## Readout name asked of the source group.
@export var readout: StringName = &""
@export var min_value: float = 0.0
@export var max_value: float = 1.0
## Total angle the hand or line can move through (degrees).
@export_range(1.0, 360.0) var sweep_deg: float = 270.0
## Direction of the middle of the sweep (degrees clockwise from up).
@export var sweep_center_deg: float = 0.0
## When set, the limits are -S..+S where S is the absolute value of this readout,
## and [member min_value] and [member max_value] are ignored.
@export var scale_readout: StringName = &""


## The (min, max) limits for a scale reading of [param scale]. The reading is
## only used when [member scale_readout] is set.
func limits(scale: float = 0.0) -> Vector2:
	if scale_readout != &"":
		var s: float = absf(scale)
		return Vector2(-s, s)
	return Vector2(min_value, max_value)


## True when the range spans zero, so the ring fills from the centre.
func is_signed(scale: float = 0.0) -> bool:
	var l: Vector2 = limits(scale)
	return l.x < 0.0 and l.y > 0.0


## 0..1 position of [param v] along the sweep (0.5 at the sweep centre of a symmetric range).
func fraction_for(v: float, scale: float = 0.0) -> float:
	var l: Vector2 = limits(scale)
	if l.y - l.x <= 0.0:
		return 0.5 if scale_readout != &"" else 0.0
	return clampf((v - l.x) / (l.y - l.x), 0.0, 1.0)


## Angle of [param v] in degrees clockwise from up. Continuous, never stepped.
func angle_for(v: float, scale: float = 0.0) -> float:
	return sweep_center_deg + (fraction_for(v, scale) - 0.5) * sweep_deg


## Angle of the start of the sweep (degrees).
func start_deg() -> float:
	return sweep_center_deg - sweep_deg * 0.5


## Ring value for [param v]: -1..1 when signed, 0..1 otherwise. Feeds
## [method DisplayDraw.ring_range].
func ring_value_for(v: float, scale: float = 0.0) -> float:
	var f: float = fraction_for(v, scale)
	return f * 2.0 - 1.0 if is_signed(scale) else f
