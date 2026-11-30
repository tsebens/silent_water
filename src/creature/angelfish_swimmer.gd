class_name AngelfishSwimmer
extends Node3D
## The generated grey reef angelfish with a [SwimModifier] on its skeleton, tuned graceful, short-striding and lively in the fins.
## Set `speed` and `turn` from outside. Bones are found by the names in the tuning.

@export var tuning: SwimTuning = preload("res://src/creature/angelfish_swim_tuning.tres")

var modifier: SwimModifier = null


func _ready() -> void:
	modifier = SwimModifier.attach(self, tuning)


func set_speed(s: float) -> void:
	if modifier != null:
		modifier.set_speed(s)


func set_turn(t: float) -> void:
	if modifier != null:
		modifier.set_turn(t)
