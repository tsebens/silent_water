class_name MorayEelSwimmer
extends Node3D
## The generated moray eel with a [SwimModifier] on its skeleton, tuned slow, with a wide wave along the whole body and almost no fins.
## Set `speed` and `turn` from outside. Bones are found by the names in the tuning.

@export var tuning: SwimTuning = preload("res://src/creature/moray_eel_swim_tuning.tres")

var modifier: SwimModifier = null


func _ready() -> void:
	modifier = SwimModifier.attach(self, tuning)


func set_speed(s: float) -> void:
	if modifier != null:
		modifier.set_speed(s)


func set_turn(t: float) -> void:
	if modifier != null:
		modifier.set_turn(t)
