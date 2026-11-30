class_name SeaTurtleTuning
extends Resource
## Every number that shapes how the sea turtle swims. Tune here, not in code.

@export_group("Bones")
@export var shell_bone: StringName = &"shell"
## Front flipper chains, root to tip.
@export var left_front_bones: PackedStringArray = PackedStringArray(["front_l0", "front_l1"])
@export var right_front_bones: PackedStringArray = PackedStringArray(["front_r0", "front_r1"])
@export var left_rear_bone: StringName = &"rear_l"
@export var right_rear_bone: StringName = &"rear_r"

@export_group("Stroke")
## Stroke frequency (Hz) at speed 0 and at speed 1. Slow: a turtle flies through the water.
@export var idle_frequency: float = 0.12
@export var swim_frequency: float = 0.45
## Share of full amplitude left at speed 0.
@export_range(0.0, 1.0) var idle_amplitude: float = 0.2
## Peak stroke (degrees) of each front flipper bone at speed 1, root to tip.
@export var front_stroke_deg: PackedFloat32Array = PackedFloat32Array([28.0, 18.0])
## Phase lag of each further front bone behind the one before, as a fraction of a cycle.
@export var front_lag_per_bone: float = 0.15

@export_group("Body")
## Rise and fall of the shell (metres) per stroke at speed 1. The body rises on the down-stroke's end.
@export var bob_height: float = 0.03
## Cycle fraction the bob lags the stroke.
@export var bob_lag: float = 0.25

@export_group("Rear flippers")
## Peak rear flipper sway (degrees) at speed 1, a gentle counter-beat to the stroke.
@export var rear_sway_deg: float = 6.0
## Rear flipper steering angle (degrees) at full `turn`: the flipper on the inside of the turn drags down.
@export var turn_rear_deg: float = 30.0

@export_group("Turn")
## Extra stroke (fraction of the stroke amplitude) on the outer front flipper, and the loss on the inner one, at full `turn`.
@export_range(0.0, 1.0) var turn_front_bias: float = 0.4
