class_name HerringSwimmer
extends Node3D
## The generated herring with a [SwimModifier] on its skeleton. Set `speed` and `turn` from outside;
## a `School` drives them from its simulation.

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


## Body-wave frequency (Hz) for a swim speed in m/s: speed / (stride x body length).
## `stride_m` > 0 overrides the tuning's stride x body length (metres per cycle).
func frequency_for_speed(mps: float, stride_m: float = 0.0) -> float:
	var metres: float = stride_m if stride_m > 0.0 else tuning.stride * tuning.body_length
	return maxf(mps, 0.0) / maxf(metres, 0.0001)


## Swim at `mps` metres per second: sets the wave frequency by the stride rule.
func set_speed_mps(mps: float, stride_m: float = 0.0) -> void:
	if modifier != null:
		modifier.set_frequency(frequency_for_speed(mps, stride_m))
