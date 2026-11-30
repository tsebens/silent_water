class_name CrabWalker
extends Node3D
## The generated crab with a [CrabModifier] on its skeleton: a sideways walk on eight legs, idle shifts, slow
## claw fingers, a `raise()` threat pose and twitching eye stalks. Set `speed` and `direction` from outside;
## there is no steering and no AI here.

@export var tuning: CrabTuning = preload("res://src/creature/crab_tuning.tres")

var modifier: CrabModifier = null


func _ready() -> void:
	modifier = CrabModifier.attach(self, tuning)


## 0 to 1. At 0 the crab stands with small idle shifts.
func set_speed(s: float) -> void:
	if modifier != null:
		modifier.set_speed(s)


## `CrabModifier.RIGHT` (toward the +X side, the `R` bones) or `CrabModifier.LEFT`.
func set_direction(d: int) -> void:
	if modifier != null:
		modifier.set_direction(d)


## Lift both claws into the threat pose, hold, and lower them.
func raise() -> void:
	if modifier != null:
		modifier.raise()
