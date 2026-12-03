class_name SuitAirSupply
extends AirSupply
## A worn dive suit's tank. Its air is already in seconds of breathing.

var suit: DiveSuitModel
var params: BreathingParams


func _init(s: DiveSuitModel, p: BreathingParams) -> void:
	suit = s
	params = p


func kind() -> StringName:
	return &"suit"


func current_o2() -> float:
	return suit.air


func passout_o2() -> float:
	return params.suit_passout_o2


func death_o2() -> float:
	return params.suit_death_o2


func net_rate() -> float:
	return suit.params.drain_rate if suit.worn else 0.0
