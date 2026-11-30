class_name AnemoneSwayTuning
extends Resource
## Every name and number that shapes how the sea anemone moves. Tune here, not in code.

@export_group("Bones")
## The column chain, base first. Both lean with the current and shorten on withdraw.
@export var column_bones: Array[StringName] = [&"col_0", &"col_1"]
## Sector bone names: this format filled with (ring, sector). Rings count from 1, sectors from 0.
@export var sector_format: String = "s%d_%d"
## Sector bones per ring, inner ring first.
@export var sector_counts: PackedInt32Array = PackedInt32Array([2, 3, 4, 5, 6])

@export_group("Sway")
## Sway cycle (Hz).
@export var sway_frequency: float = 0.25
## Turns of wave phase once round the crown: the wave runs from sector to sector.
@export var wave_turns: float = 1.0
## Cycle fraction each ring lags the one inside it: the wave runs out from the inner rings.
@export var ring_lag: float = 0.12
## Peak sway (degrees) per ring, inner first. The outer rings move more.
@export var sway_deg: PackedFloat32Array = PackedFloat32Array([3.0, 5.0, 7.0, 9.0, 12.0])
## Sideways (tangential) sway as a share of the radial sway, a quarter cycle behind it.
@export var tangent_ratio: float = 0.5

@export_group("Current")
## Column lean downstream (degrees) per column bone at full strength.
@export var column_lean_deg: PackedFloat32Array = PackedFloat32Array([5.0, 8.0])
## Extra lean downstream (degrees) per ring of sectors at full strength.
@export var crown_lean_deg: PackedFloat32Array = PackedFloat32Array([2.0, 3.0, 4.0, 6.0, 8.0])
## The sway is this much larger at full strength (0.5 = half as much again).
@export var current_sway_gain: float = 0.5

@export_group("Withdraw")
## Seconds to pull in, to hold, and to relax back to rest.
@export var withdraw_in_s: float = 0.5
@export var withdraw_hold_s: float = 1.5
@export var withdraw_out_s: float = 4.0
## Inward tilt (degrees) per ring when fully withdrawn. More than a ring's lean folds it past upright.
@export var withdraw_tilt_deg: PackedFloat32Array = PackedFloat32Array([10.0, 30.0, 50.0, 65.0, 80.0])
## Fraction of its length the column loses along its own axis when fully withdrawn.
@export var column_shorten: float = 0.25
