class_name SchoolTuning
extends Resource
## Every number that shapes a school of fish: who is in it, how the fish
## see each other, and the noisy circle that leads them. Tune here, not in code.
## Read by `SchoolSim`. Lengths in metres, times in seconds, angles in degrees.

@export_group("School")
@export var count: int = 12
## Scene each follower is built from (read by whatever presents the school).
@export var fish_scene: PackedScene = preload("res://src/creature/herring_swimmer.tscn")
## Seed for spawn, per-fish variation, wander and the guide's noise.
@export var seed_value: int = 1
## Full size of the box fish spawn in, centred on the guide's starting point.
@export var spawn_volume: Vector3 = Vector3(8.0, 3.0, 8.0)

@export_group("Zones")
## Couzin zones. Repulsion is the base radius; orientation and attraction are
## outer radii measured from the fish, each wider than the last.
@export var repulsion_radius: float = 0.8
@export var orientation_radius: float = 3.0
@export var attraction_radius: float = 8.0
## Total angle of the blind volume behind each fish (degrees).
@export_range(0.0, 180.0) var blind_angle_deg: float = 60.0
## How many nearest (topological) neighbours each fish attends to.
@export var neighbour_count: int = 7
@export var repulsion_weight: float = 1.0
@export var orientation_weight: float = 1.0
@export var attraction_weight: float = 1.0
## How strongly every fish is drawn toward the guide, against the zones.
@export var guide_weight: float = 0.35

@export_group("Motion")
## Steering acceleration cap (m/s^2); a step changes velocity by at most this times dt.
@export var max_force: float = 3.0
@export var preferred_speed: float = 2.3
@export var min_speed: float = 1.0
@export var max_speed: float = 3.2
## Time constant (s) over which a fish's desired heading is eased in.
@export var heading_smoothing: float = 0.25
## Per-fish spread (fraction, +/-) of preferred speed and repulsion radius.
@export_range(0.0, 0.9) var speed_spread: float = 0.12
@export_range(0.0, 0.9) var spacing_spread: float = 0.2
## Strength (weight against a unit heading) and rate (Hz) of each fish's slow wander.
@export var wander_strength: float = 0.5
@export var wander_rate: float = 0.08
## Distance (m) a fish travels per body-wave cycle, and the most it banks into a turn
## (degrees). Read by the presenter, not the sim.
@export var stride_length: float = 0.45
@export var bank_limit_deg: float = 35.0

@export_group("Vertical limit")
## When on, fish are held between [member limit_min_y] and [member limit_max_y] (school space) and never leave it.
@export var limit_y: bool = false
@export var limit_min_y: float = 0.0
@export var limit_max_y: float = 0.0

@export_group("Guide circle")
@export var circle_centre: Vector3 = Vector3(0.0, -30.0, 0.0)
@export var circle_radius: float = 20.0
## Seconds per lap at the nominal speed.
@export var lap_time: float = 60.0
## Height of the guide above the circle centre.
@export var circle_height: float = 0.0
## Noise amplitudes: metres for radius and height, fraction of speed for speed.
@export var radius_noise_amplitude: float = 4.0
@export var height_noise_amplitude: float = 3.0
@export_range(0.0, 0.9) var speed_noise_amplitude: float = 0.2
## Noise rates (Hz); slow enough that a lap takes several cycles to repeat.
@export var radius_noise_rate: float = 0.037
@export var height_noise_rate: float = 0.029
@export var speed_noise_rate: float = 0.043

@export_group("Avoidance")
## How the whole school reacts to the sub: its trigger radius, speed-up and hull padding come from here.
## Null means the school ignores the sub. Only read when the sim is given a sub to step against.
@export var avoidance: AvoidanceTuning = null
## Weight of the turn away from the sub, against a unit zone heading, while the school flees.
@export var flee_weight: float = 3.0
