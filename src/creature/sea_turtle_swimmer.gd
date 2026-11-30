class_name SeaTurtleSwimmer
extends Node3D
## The generated sea turtle with a [SeaTurtleModifier] on its skeleton.
## Set `speed` and `turn` from outside. Bones are found by the names in the tuning.

@export var tuning: SeaTurtleTuning = preload("res://src/creature/sea_turtle_tuning.tres")

var modifier: SeaTurtleModifier = null


func _ready() -> void:
	modifier = SeaTurtleModifier.attach(self, tuning)


func set_speed(s: float) -> void:
	if modifier != null:
		modifier.set_speed(s)


func set_turn(t: float) -> void:
	if modifier != null:
		modifier.set_turn(t)
