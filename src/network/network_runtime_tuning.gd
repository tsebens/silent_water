class_name NetworkRuntimeTuning
extends Resource
## Tunables of the live network model (charging, splicing, shock, leads, relight). Layout tuning is `NetworkTuning`.

## Amperage of a subnetwork at which charging reaches the depot rate; below, it is interpolated from the generator rate.
@export var full_charge_amperage: float = 400.0
## Battery charge rate (fraction of capacity per second) of the sub's own generator, the floor while connected and live.
@export var generator_charge_rate: float = 0.002
## Charge rate of the air depot, the ceiling.
@export var depot_charge_rate: float = 0.01
## Shape of the charging curve over amperage / full_charge_amperage (1 linear; above 1 favours strong subnetworks).
@export var charge_curve_exponent: float = 1.0

## Seconds a diver holds to splice a dead line, and a live line.
@export var splice_seconds_dead: float = 8.0
@export var splice_seconds_live: float = 3.0
## Chance (0..1) a live splice shocks the diver, and the severity passed to the dive suit (0..1).
@export_range(0.0, 1.0) var shock_odds: float = 0.4
@export_range(0.0, 1.0) var shock_severity: float = 0.5

## Length (m) of the cable lead at a field junction.
@export var lead_length_m: float = 12.0
## Markers relit per second after a line is restored.
@export var relight_markers_per_second: float = 4.0


func is_valid() -> bool:
	return full_charge_amperage > 0.0 and generator_charge_rate >= 0.0 \
		and depot_charge_rate >= generator_charge_rate and charge_curve_exponent > 0.0 \
		and splice_seconds_dead > 0.0 and splice_seconds_live > 0.0 \
		and splice_seconds_live <= splice_seconds_dead \
		and lead_length_m > 0.0 and relight_markers_per_second > 0.0


## Battery charge rate for a subnetwork carrying this amperage; 0 when dead.
func charge_rate(amperage: float) -> float:
	if amperage <= 0.0:
		return 0.0
	var t: float = pow(clampf(amperage / full_charge_amperage, 0.0, 1.0), charge_curve_exponent)
	return lerpf(generator_charge_rate, depot_charge_rate, t)
