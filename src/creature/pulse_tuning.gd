@tool
class_name PulseTuning
extends Resource
## Every number that shapes how a jellyfish pulses. Tune here, not in code. Bone names are generic: a tuning Resource
## names the bones of one rig, so any jellyfish with a rim and trailing chains can reuse `PulseModifier`.

@export_group("Bones")
## The bone the whole body hangs from; it bobs.
@export var root_bone: StringName = &"root"
## Bell rim bones; each contracts toward the bell's axis and relaxes again.
@export var rim_bones: PackedStringArray = PackedStringArray()
## Arm and tentacle bones, chain after chain, each chain root to tip.
@export var trail_bones: PackedStringArray = PackedStringArray()
## Bones per chain in `trail_bones`.
@export var trail_chain_length: int = 3

@export_group("Rhythm")
## Pulses per second at intensity 0 and at intensity 1.
@export var min_frequency: float = 0.3
@export var max_frequency: float = 1.0
## Share of each cycle spent squeezing (0.5 is a symmetric pulse; less is a quick squeeze and a slow recovery).
@export_range(0.1, 0.9) var squeeze_share: float = 0.35
## Share of full amplitude left at intensity 0.
@export_range(0.0, 1.0) var min_amplitude: float = 0.4

@export_group("Motion")
## Peak rim bend (degrees) at full contraction and intensity 1.
@export var rim_deg: float = 18.0
## Rise (m) of the body at full contraction, and how far it sinks (m) when fully relaxed.
@export var bob_height: float = 0.02
@export var sink_height: float = 0.006
## Peak swing (degrees) of a trailing bone, scaled up toward the tip.
@export var trail_deg: float = 14.0
## Phase lag per bone along a trailing chain, as a fraction of a cycle.
@export var trail_lag: float = 0.12
## Outward tilt (degrees) added to every trailing bone's swing, about the same axis, so the innermost point of the swing
## stops short of the centre line. 0 leaves the swing as `trail_angle()` gives it.
@export var trail_splay_deg: float = 0.0
