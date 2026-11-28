class_name HerringSwimmer
extends Node3D
## The generated herring with a [SwimModifier] on its skeleton. Set `speed` and `turn` from outside;
## nothing in the game drives them yet.

@export var tuning: SwimTuning = preload("res://src/creature/herring_swim_tuning.tres")

var modifier: SwimModifier = null


func _ready() -> void:
	modifier = SwimModifier.attach(self, tuning)


func set_speed(s: float) -> void:
	if modifier != null:
		modifier.set_speed(s)


func set_turn(t: float) -> void:
	if modifier != null:
		modifier.set_turn(t)
