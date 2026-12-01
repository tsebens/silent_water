class_name DiveSuitModel
extends RefCounted
## Pure model of one dive suit: air that drains while worn and refills when it
## is off, plus the effects at the current state. Tunables are in DiveSuitParams.

const WARN_NONE: int = 0
const WARN_LOW: int = 1
const WARN_CRITICAL: int = 2

var params: DiveSuitParams
## Seconds of air left.
var air: float
var worn: bool = false
## Seconds of stagger left, and the length of the stagger it began with.
var stagger_left: float = 0.0
var stagger_total: float = 0.0


func _init(p: DiveSuitParams = null) -> void:
	params = p if p != null else DiveSuitParams.new()
	air = params.air_capacity_seconds


func air_fraction() -> float:
	return clampf(air / maxf(params.air_capacity_seconds, 0.0001), 0.0, 1.0)


func is_empty() -> bool:
	return air <= 0.0


func set_worn(value: bool) -> void:
	worn = value


## Advance by [param dt] seconds. Worn drains; not worn holds, or refills when
## [param refilling] is true.
func step(dt: float, refilling: bool = false) -> void:
	stagger_left = maxf(stagger_left - dt, 0.0)
	if worn:
		air = maxf(air - params.drain_rate * dt, 0.0)
	elif refilling:
		air = minf(air + params.refill_rate * dt, params.air_capacity_seconds)


## True while the suit is worn and has air: the wearer breathes the suit's air.
func protects() -> bool:
	return worn and not is_empty()


## Ambient air as the wearer experiences it: clean while protected, else as given.
## Returns [co2_ppm, o2].
func filter_ambient(co2_ppm: float, cabin_o2: float) -> Array[float]:
	if protects():
		return [params.protected_co2_ppm, params.protected_o2]
	return [co2_ppm, cabin_o2]


## View narrowing, 0 to 1. 0 when not worn.
func view_narrowing() -> float:
	return params.view_narrowing_worn if worn else 0.0


## Walk-speed multiplier. 1 when not worn; reduced while staggered by a shock.
func speed_multiplier() -> float:
	if not worn:
		return 1.0
	return params.speed_multiplier_worn * _stagger_factor()


## Shock the wearer. [param severity] is 0 to 1: it drains a fraction of the
## air supply and starts a stagger that lengthens with severity. An unworn suit
## is unaffected, because the shock never reaches the diver.
func apply_shock(severity: float) -> void:
	var s: float = clampf(severity, 0.0, 1.0)
	if not worn or s <= 0.0:
		return
	air = maxf(air - s * params.shock_air_fraction * params.air_capacity_seconds, 0.0)
	var length: float = s * params.shock_stagger_seconds
	if length > stagger_left:
		stagger_left = length
		stagger_total = length


## Spend a fixed [param amount] of air (a thruster burst). Does nothing and
## returns false when there is less than that left.
func spend_air(amount: float) -> bool:
	if amount < 0.0 or air < amount:
		return false
	air -= amount
	return true


func is_staggered() -> bool:
	return worn and stagger_left > 0.0


## 1 with no stagger, easing from the shock multiplier back to 1 as it runs out.
func _stagger_factor() -> float:
	if stagger_left <= 0.0 or stagger_total <= 0.0:
		return 1.0
	var t: float = stagger_left / stagger_total
	return lerpf(1.0, params.shock_speed_multiplier, t)


## Low-air warning level: WARN_NONE, WARN_LOW or WARN_CRITICAL. Only while worn.
func warning_level() -> int:
	if not worn:
		return WARN_NONE
	var f: float = air_fraction()
	if f <= params.critical_air_fraction:
		return WARN_CRITICAL
	if f <= params.low_air_fraction:
		return WARN_LOW
	return WARN_NONE
