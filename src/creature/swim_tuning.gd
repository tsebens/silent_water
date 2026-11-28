class_name SwimTuning
extends Resource
## Every number that shapes how a fish swims. Tune here, not in code.

@export_group("Bones")
## Spine bones, nose to tail. The first is the nose.
@export var spine_bones: PackedStringArray = PackedStringArray(["spine0", "spine1", "spine2", "spine3", "spine4"])
@export var tail_bone: StringName = &"tail"
@export var dorsal_bones: PackedStringArray = PackedStringArray(["dorsal"])
## Pectoral and pelvic fins, left first; the right bone flaps the opposite way.
@export var pectoral_bones: PackedStringArray = PackedStringArray(["pectoral_l", "pectoral_r"])
@export var pelvic_bones: PackedStringArray = PackedStringArray(["pelvic_l", "pelvic_r"])

@export_group("Wave")
## Body wave frequency (Hz) at speed 0 (idle) and at speed 1.
@export var idle_frequency: float = 0.5
@export var swim_frequency: float = 2.2
## Phase lag per bone along the body, as a fraction of a cycle (wavelength = 1 / this, in bones).
@export var lag_per_bone: float = 0.16
## Peak yaw (degrees) of a body bone, scaled by `amplitude_curve` (x: 0 nose to 1 tail).
@export var max_yaw_deg: float = 30.0
@export var amplitude_curve: Curve = null
## Share of full amplitude left at speed 0.
@export_range(0.0, 1.0) var idle_amplitude: float = 0.12
## The tail follows the last spine bone with this much more lag (cycle fraction) and amplitude.
@export var tail_extra_lag: float = 0.08
@export var tail_extra_amplitude: float = 1.4

@export_group("Turn")
## Spine bend (degrees) added at full `turn`, scaled by `amplitude_curve`.
@export var turn_bend_deg: float = 18.0

@export_group("Fins")
@export var pectoral_frequency: float = 0.8
@export var pectoral_deg: float = 10.0
## Extra pectoral amplitude (as a multiple of the base) at full turn or at speed 0.
@export var pectoral_turn_gain: float = 1.5
@export var pectoral_idle_gain: float = 1.0
@export var dorsal_deg: float = 1.5
@export var pelvic_deg: float = 2.0
@export var flutter_frequency: float = 3.0
## Slight flutter on every fin, degrees.
@export var flutter_deg: float = 1.0


func _init() -> void:
	if amplitude_curve == null:
		amplitude_curve = default_curve()


## Amplitude grows toward the tail; the nose barely moves.
static func default_curve() -> Curve:
	var c: Curve = Curve.new()
	c.add_point(Vector2(0.0, 0.03))
	c.add_point(Vector2(0.5, 0.35))
	c.add_point(Vector2(1.0, 1.0))
	return c
