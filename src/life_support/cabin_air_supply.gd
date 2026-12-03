class_name CabinAirSupply
extends AirSupply
## The sub's cabin air: the O2 tank then the cabin's own O2, in breather-seconds.
## The draw is everyone breathing it, survivors aboard included; nothing produces O2.

var readouts: LifeSupportReadouts
var params: BreathingParams


func _init(r: LifeSupportReadouts, p: BreathingParams) -> void:
	readouts = r
	params = p


func kind() -> StringName:
	return &"cabin"


func current_o2() -> float:
	var lp: LifeSupportParams = readouts.params
	return readouts.o2_level / maxf(lp.o2_tank_per_crew_per_s, 0.0000001) \
		+ readouts.cabin_o2 / maxf(lp.cabin_o2_fall_per_crew_per_s, 0.0000001)


func passout_o2() -> float:
	return params.cabin_passout_o2


func death_o2() -> float:
	return params.cabin_death_o2


func net_rate() -> float:
	return float(readouts.breathers())
