class_name SquidJetTuning
extends Resource
## Every number that shapes how the squid jets. Tune here, not in code.

@export_group("Bones")
@export var mantle_bone: StringName = &"mantle"
@export var head_bone: StringName = &"head"
@export var left_fin_bone: StringName = &"fin_l"
@export var right_fin_bone: StringName = &"fin_r"
## Arm and tentacle bones, chain after chain, each chain root to tip.
@export var trail_bones: PackedStringArray = PackedStringArray([
	"arm_0_0", "arm_0_1", "arm_1_0", "arm_1_1", "arm_2_0", "arm_2_1", "arm_3_0", "arm_3_1",
	"arm_4_0", "arm_4_1", "arm_5_0", "arm_5_1", "arm_6_0", "arm_6_1", "arm_7_0", "arm_7_1",
	"tentacle_l_0", "tentacle_l_1", "tentacle_l_2", "tentacle_r_0", "tentacle_r_1", "tentacle_r_2"])
## Bones per chain in `trail_bones`. Arms have two, tentacles three; the longest is used for the lag.
@export var trail_chain_lengths: PackedInt32Array = PackedInt32Array([2, 2, 2, 2, 2, 2, 2, 2, 3, 3])

@export_group("Rhythm")
## Jets per second at speed 0 and at speed 1.
@export var idle_frequency: float = 0.35
@export var jet_frequency: float = 1.2
## Share of each cycle spent squeezing (a quick jet, a slow refill).
@export_range(0.1, 0.9) var squeeze_share: float = 0.3
## Share of full amplitude left at speed 0.
@export_range(0.0, 1.0) var idle_amplitude: float = 0.3

@export_group("Mantle")
## How far the mantle narrows (fraction of its width) at the peak of a squeeze, at speed 1.
@export_range(0.0, 0.5) var mantle_squeeze: float = 0.14
## Surge (metres) of the whole body along its length per jet at speed 1; the animal glides in place otherwise.
@export var surge: float = 0.02

@export_group("Fins")
## Ripple of the fins (degrees about their length) at speed 1.
@export var fin_deg: float = 22.0
## Ripples per jet cycle.
@export var fin_waves: float = 2.0

@export_group("Arms")
## Peak streaming bend (degrees) of an arm or tentacle bone at the peak of a jet, growing toward the tip.
@export var trail_deg: float = 16.0
## Phase lag per bone along a chain, as a fraction of a cycle.
@export var trail_lag: float = 0.1

@export_group("Turn")
## Head yaw (degrees) at full `turn`; positive turn is toward +X (the left).
@export var turn_head_deg: float = 25.0
## Extra fin ripple (fraction) on the outer fin at full turn, lost on the inner one.
@export_range(0.0, 1.0) var turn_fin_bias: float = 0.5
