class_name StingrayGlideTuning
extends Resource
## Every number that shapes how the stingray glides. Tune here, not in code.

@export_group("Bones")
## Spine bones, nose first; they follow the wave lightly.
@export var spine_bones: PackedStringArray = PackedStringArray(["spine0", "spine1", "spine2", "spine3", "spine4", "spine5"])
## Tail chain, root to tip; it trails the body.
@export var tail_bones: PackedStringArray = PackedStringArray(["tail0", "tail1", "tail2", "tail3", "tail4"])
## Wing chains, root to tip, left then right. The right wing is the mirror of the left.
@export var left_wing_bones: PackedStringArray = PackedStringArray(["wing_l0", "wing_l1", "wing_l2", "wing_l3"])
@export var right_wing_bones: PackedStringArray = PackedStringArray(["wing_r0", "wing_r1", "wing_r2", "wing_r3"])

@export_group("Wave")
## Wing wave frequency (Hz) at speed 0 and at speed 1. Slow: a ray glides.
@export var idle_frequency: float = 0.15
@export var swim_frequency: float = 0.6
## Phase lag per wing bone, outward, as a fraction of a cycle. The wave runs along the wing.
@export var wing_lag_per_bone: float = 0.12
## Peak flap (degrees) of each wing bone at speed 1, root to tip.
@export var wing_flap_deg: PackedFloat32Array = PackedFloat32Array([4.0, 8.0, 13.0, 18.0])
## Share of full amplitude left at speed 0.
@export_range(0.0, 1.0) var idle_amplitude: float = 0.25
## The wave runs on down the body: spine bone k lags the wing wave by k x this (cycle fraction).
@export var spine_lag_per_bone: float = 0.05
## Peak spine pitch (degrees) at speed 1.
@export var spine_flex_deg: float = 1.5

@export_group("Tail")
## Cycle fraction the tail root lags the last spine bone, and each further tail bone lags the one before.
@export var tail_body_lag: float = 0.25
@export var tail_lag_per_bone: float = 0.1
## Peak tail sway (degrees) per tail bone at speed 1.
@export var tail_sway_deg: PackedFloat32Array = PackedFloat32Array([2.0, 4.0, 6.0, 8.0, 10.0])

@export_group("Turn")
## Wing bank (degrees) at the tip at full `turn`: positive turn lowers the left (+X) wing and raises the right.
@export var turn_bank_deg: float = 10.0
## Tail bend (degrees) added at full `turn`, spread along the tail.
@export var turn_tail_deg: float = 12.0
