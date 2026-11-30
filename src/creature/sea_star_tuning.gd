class_name SeaStarTuning
extends Resource
## Every name and number that shapes how the sea star moves. Tune here, not in code.

@export_group("Bones")
@export var root_bone: StringName = &"root"
## Arm bone names: `arm_bone_format` filled with (arm index, bone index within the arm, root first).
@export var arm_bone_format: String = "arm%d_%d"
@export var arm_count: int = 5
@export var bones_per_arm: int = 4

@export_group("Flex")
## Arm curl cycle (Hz): slow. Each arm runs its own phase.
@export var flex_frequency: float = 0.07
## Peak tip lift (degrees) per arm bone, root end first. Lift only: the arms never press below the rest pose.
@export var lift_deg: PackedFloat32Array = PackedFloat32Array([2.0, 4.0, 6.0, 8.0])
## Peak sideways bend (degrees) per arm bone, about the vertical.
@export var side_deg: PackedFloat32Array = PackedFloat32Array([1.5, 3.0, 4.0, 5.0])
## The sideways bend runs at this multiple of the flex frequency.
@export var side_ratio: float = 0.6
## Cycle fraction each arm bone lags the one before it.
@export var lag_per_bone: float = 0.1

@export_group("Crawl")
## Glide speed (m/s) at crawl 1.
@export var crawl_speed: float = 0.004
## Index of the leading arm; the glide goes the way it points.
@export var lead_arm: int = 0
## Step cycle (Hz) at crawl 1: the leading tip lifts and lowers once per cycle.
@export var step_frequency: float = 0.1
## Leading arm lift (degrees) per arm bone at the top of a step, at crawl 1.
@export var lead_lift_deg: PackedFloat32Array = PackedFloat32Array([4.0, 8.0, 14.0, 20.0])
## Trailing arms sweep back (degrees of yaw about the vertical, away from the heading) at crawl 1.
@export var trail_sweep_deg: float = 6.0
## Trailing arms also lift a little (degrees on the tip bone) at crawl 1, in time with the step.
@export var trail_lift_deg: float = 2.0
