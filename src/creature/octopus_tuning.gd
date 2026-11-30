class_name OctopusTuning
extends Resource
## Every number that shapes how the octopus moves. Tune here, not in code. Lengths are metres, angles degrees.
## Arm bones turn about their local +Z axis (positive lifts the tip, curling it up) and the arm's root bone about +Y.

@export_group("Bones")
## The octopus scene's child that holds the body skeleton, and the bones in it.
@export var body_node: StringName = &"Body"
@export var body_bone: StringName = &"body"
## Mantle bones, root first.
@export var mantle_bones: PackedStringArray = PackedStringArray(["mantle_0", "mantle_1"])
## The arms are the scene's instances named `<arm_node_prefix><k>`; each has bones `<arm_bone_prefix><j>`, root first.
@export var arm_node_prefix: String = "Arm"
@export var arm_count: int = 8
@export var arm_bone_prefix: String = "arm_"
@export var arm_bone_count: int = 6

@export_group("Arms")
## Curl cycle rate (Hz).
@export var arm_frequency: float = 0.12
## Phase step (radians) between consecutive arms, so no two arms are in step.
@export var arm_phase_step: float = 2.4
## Phase lag (cycles) of each bone behind the one before it: the wave runs root to tip.
@export var wave_lag: float = 0.09
## Peak curl (degrees) of each bone, root first. The tip curls most. They sum to under 90 so a curl only ever lifts an
## arm off the seabed.
@export var curl_deg: PackedFloat32Array = PackedFloat32Array([1.0, 3.0, 6.0, 10.0, 16.0, 22.0])

@export_group("Breathing")
## Mantle swell rate (Hz).
@export var breath_frequency: float = 0.2
## Peak swell of each mantle bone (share of its size), and the phase lag (radians) of each behind the one before.
@export var breath_amount: PackedFloat32Array = PackedFloat32Array([0.04, 0.06])
@export var breath_lag: float = 0.6

@export_group("Crawl")
## Reach-and-pull cycle rate (Hz) at crawl 1.
@export var crawl_frequency: float = 0.5
## Phase step (radians) between consecutive arms' reaches.
@export var crawl_arm_step: float = 1.3
## An arm leads when its outward direction's forward (+Z) part passes `lead_min`, fully by `lead_full`.
@export var lead_min: float = 0.2
@export var lead_full: float = 0.7
## Share of the way a leading arm swings toward straight ahead at crawl 1, and the most it may turn (degrees).
@export_range(0.0, 1.0) var lead_swing: float = 0.6
@export var lead_yaw_max_deg: float = 40.0
## Share of the idle curl a leading arm gives up at crawl 1: it stretches out.
@export_range(0.0, 1.0) var crawl_uncurl: float = 0.7
## Peak lift (degrees) of each bone of a reaching arm, root first, as it reaches.
@export var reach_lift_deg: PackedFloat32Array = PackedFloat32Array([4.0, 6.0, 8.0, 8.0, 6.0, 4.0])
## How far (m) the body is pulled forward at crawl 1, and how far (radians) it lags the reach.
@export var pull: float = 0.012
@export var pull_lag: float = 1.6
