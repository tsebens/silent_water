class_name CrabTuning
extends Resource
## Every number that shapes how the crab moves. Tune here, not in code. Lengths are metres, angles degrees.
## "R" is the +X side of the asset (the side its `legR*` and `clawR_*` bones are on), "L" the -X side.

@export_group("Bones")
## Side letters, in the order the bones are named: `leg<side><slot>_<segment>`, `claw<side>_<part>`, `eye<side>`.
@export var sides: PackedStringArray = PackedStringArray(["R", "L"])
## Leg slots per side (front to back) and bones per leg chain.
@export var leg_slots: int = 4
@export var leg_segments: int = 4
@export var carapace_bone: StringName = &"carapace"
## Claw chain, root to hand: `claw<side>_<part>`; the moving finger is separate. Empty for a walker with no claws: no claw
## bone is looked for or driven.
@export var claw_parts: PackedStringArray = PackedStringArray(["arm0", "arm1", "palm"])
@export var finger_part: StringName = &"finger"
## Sides that have an eye bone `eye<side>`. Empty for a crab with no eyes: no eye bone is looked for or driven.
@export var eye_sides: PackedStringArray = PackedStringArray(["R", "L"])

@export_group("Gait")
## Walk forward along +Z (and back along -Z) instead of sideways along X.
@export var travel_forward: bool = false
## Cycle rate (Hz) at the lowest and highest walking speed. One cycle is two steps of each leg group.
@export var walk_frequency_min: float = 0.8
@export var walk_frequency_max: float = 2.2
## Speed (0 to 1) at which the walk is fully on; below it the stride and lift fade out so the crab settles to idle.
@export_range(0.001, 1.0) var walk_fade_speed: float = 0.08
## Foot travel along X over one stance (m) at speed 1, and its share kept at the lowest walking speed.
@export var stride: float = 0.024
@export_range(0.0, 1.0) var stride_slow_share: float = 0.6
## Peak height (m) a swinging foot is lifted.
@export var lift: float = 0.011
## Share of the foot's displacement the knee takes up before the last two segments solve the rest.
@export_range(0.0, 1.0) var knee_share: float = 0.6
## The tip lies past the last joint along the shin by these shares (X, Z) and on the floor in Y.
@export var tip_follow: Vector2 = Vector2(0.4, 0.8)
## For a 3-bone leg (`leg_segments` = 3) the tip is this far (m) from the last bone's head: X is outward (mirrored for the
## -X side), Z along the body; Y is the floor. Unused by 4-bone legs.
@export var foot_reach: Vector3 = Vector3(0.009, 0.0, -0.01)

@export_group("Body")
## Carapace bob (m) with each step, two steps per cycle.
@export var bob: float = 0.0016
## Idle shift: sideways sway (m) and yaw (degrees) of the carapace, and the rate (Hz) of both.
@export var idle_sway: float = 0.0018
@export var idle_yaw_deg: float = 2.0
@export var idle_frequency: float = 0.11

@export_group("Claws")
## Moving finger opening (degrees) at its slow-breathing minimum and maximum, and each side's rate (Hz).
## The two rates differ so the fingers never move in step.
@export var finger_min_deg: float = 2.0
@export var finger_max_deg: float = 22.0
@export var finger_frequency: PackedFloat32Array = PackedFloat32Array([0.17, 0.12])
## Sign of the yaw that opens the finger on the first side; the other side mirrors it.
@export var finger_open_sign: float = -1.0
## Threat pose: lift (degrees) of arm0, arm1 and the palm, the finger opening, and the timing (seconds).
@export var raise_lift_deg: PackedFloat32Array = PackedFloat32Array([30.0, 30.0, 15.0])
@export var raise_finger_deg: float = 40.0
@export var raise_rise_time: float = 0.25
@export var raise_hold_time: float = 1.5
@export var raise_fall_time: float = 0.6

@export_group("Eyes")
## A stalk twitches now and then: a gap between twitches (seconds), how long one lasts, and its size (degrees).
@export var twitch_gap_min: float = 1.5
@export var twitch_gap_max: float = 6.0
@export var twitch_time: float = 0.22
@export var twitch_deg: float = 14.0
