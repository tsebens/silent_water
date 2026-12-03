class_name ZoneAirSupply
extends AirSupply
## The air of the facility zone a person stands in.

var air: ZoneAir
var zone: StringName


func _init(a: ZoneAir, z: StringName) -> void:
	air = a
	zone = z


func kind() -> StringName:
	return &"zone"


func current_o2() -> float:
	return air.o2_of(zone)


func passout_o2() -> float:
	return air.tuning.passout_o2


func death_o2() -> float:
	return air.tuning.death_o2


func net_rate() -> float:
	return air.net_rate(zone)
