class_name LanternfishSwimmer
extends HerringSwimmer
## The generated lanternfish with a [SwimModifier] on its skeleton, tuned quick, gentle and small.
## A [HerringSwimmer] in interface, so a [School] can drive it; only the tuning differs. Set `speed` and `turn`
## from outside. Bones are found by the names in the tuning.


func _init() -> void:
	tuning = preload("res://src/creature/lanternfish_swim_tuning.tres")
