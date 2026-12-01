class_name AvoidanceTuning
extends Resource
## How one species reacts to the sub. Tune here, not in code.

enum Mode { FLEE, CURIOUS }

@export var mode: Mode = Mode.FLEE
## Distance (m) from the padded hull inside which the creature reacts.
@export var trigger_radius: float = 25.0
## Speed multiplier the swim behaviour applies while fleeing.
@export var flee_speed_multiplier: float = 2.5
## How fast (m/s) the avoidance offset moves the creature away from the sub.
@export var flee_push_speed: float = 6.0
## Radius (m) of the creature's body sphere. The hull's padding is added to it.
@export var body_radius: float = 0.5
## Curious: distance (m) from the padded hull it approaches to.
@export var curious_standoff: float = 8.0
## Curious: how fast (m/s) it approaches.
@export var curious_approach_speed: float = 3.0
## Curious: seconds it holds at the stand-off before losing interest.
@export var hold_time: float = 4.0
## Curious: if the sub closes on it faster than this (m/s) it flees instead.
@export var give_up_closing_speed: float = 4.0
## How fast (m/s) the offset relaxes to zero once the sub is clear.
@export var recover_rate: float = 2.0
