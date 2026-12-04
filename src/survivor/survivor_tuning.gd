class_name SurvivorTuning
extends Resource
## How a following survivor moves. Distances in metres, speed in m/s.

## Follows until this close to the leader, then holds.
@export var stop_distance: float = 1.8
## Beyond this distance from the leader the survivor stops following and waits.
@export var lead_limit: float = 12.0
## Walking speed while following.
@export var follow_speed: float = 2.4

## Seconds of good air an unconscious survivor needs before they wake.
@export var recover_hold: float = 5.0
