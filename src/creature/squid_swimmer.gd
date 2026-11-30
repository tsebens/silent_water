class_name SquidSwimmer
extends Node3D
## The generated squid with a [SquidJet] on its skeleton. Set `speed` and `turn` from outside.

@export var tuning: SquidJetTuning = preload("res://src/creature/squid_jet_tuning.tres")

var modifier: SquidJet = null


func _ready() -> void:
	modifier = SquidJet.attach(self, tuning)


func set_speed(s: float) -> void:
	if modifier != null:
		modifier.set_speed(s)


func set_turn(t: float) -> void:
	if modifier != null:
		modifier.set_turn(t)
