class_name SharkSwimmer
extends Node3D
## The generated grey reef shark with a [SwimModifier] on its skeleton, tuned slow and wide.
## Set `speed` and `turn` from outside. Bones are found by the names in the tuning.

@export var tuning: SwimTuning = preload("res://src/creature/shark_swim_tuning.tres")

var modifier: SwimModifier = null


func _ready() -> void:
	modifier = SwimModifier.attach(self, tuning)


func set_speed(s: float) -> void:
	if modifier != null:
		modifier.set_speed(s)


func set_turn(t: float) -> void:
	if modifier != null:
		modifier.set_turn(t)
