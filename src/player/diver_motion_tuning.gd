class_name DiverMotionTuning
extends Resource
## Every tunable of a diver walking the seabed in a suit and hopping with
## pneumatic bursts. Distances in metres, times in seconds, air in suit seconds.

@export_group("Walking")
## Top walking speed (m/s).
@export var walk_speed: float = 2.2
## Speed gained per second while there is input (m/s²).
@export var acceleration: float = 6.0
## Speed lost per second with no input (m/s²).
@export var deceleration: float = 9.0
## Body turn rate (rad/s): how fast the body follows the way it is steered.
@export var body_turn_rate: float = 2.0
## Look turn rate (rad/s): how fast the view turns.
@export var look_turn_rate: float = 3.5
## Tallest step the diver walks up (m).
@export var step_up_height: float = 0.35
## How much a slope speeds up or slows down walking (as Player's slope effect).
@export var slope_speed_effect: float = 1.5

@export_group("Body")
@export var body_height: float = 2.0
@export var body_girth: float = 0.9

@export_group("Interaction")
## How far the diver reaches (m).
@export var reach_distance: float = 1.6
## Time from pressing use to the interaction starting.
@export var interaction_start_time: float = 0.25
## Time held at a panel.
@export var panel_hold_time: float = 0.8
## Time held turning a valve.
@export var valve_hold_time: float = 2.5

@export_group("Bursts")
## Air an upward burst spends.
@export var burst_up_air_cost: float = 20.0
## Air a forward burst spends.
@export var burst_forward_air_cost: float = 15.0
## Upward speed an upward burst gives (m/s).
@export var burst_up_impulse: float = 4.0
## Speed a forward burst adds along the facing (m/s).
@export var burst_forward_impulse: float = 4.5
## Seconds after a burst before the next is allowed.
@export var burst_cooldown: float = 1.2
## Highest the diver rises above the seabed (m).
@export var rise_cap: float = 2.2
## Speed that bursts bleed off while airborne (m/s²).
@export var burst_decay: float = 6.0
## Speed the diver sinks back to the seabed at (m/s).
@export var sink_rate: float = 0.8
