class_name SailfishSwimmer
extends Node3D
## The generated sailfish with a [SwimModifier] on its skeleton, tuned fast with a tight tail beat and a stiff body.
## Set `speed` and `turn` from outside. Bones are found by the names in the tuning.

@export var tuning: SwimTuning = preload("res://src/creature/sailfish_swim_tuning.tres")

var modifier: SwimModifier = null


func _ready() -> void:
	modifier = SwimModifier.attach(self, tuning)


func set_speed(s: float) -> void:
	if modifier != null:
		modifier.set_speed(s)


func set_turn(t: float) -> void:
	if modifier != null:
		modifier.set_turn(t)
