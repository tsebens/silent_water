class_name TunnelKit
extends Resource
## The physical rules a station's tunnels are routed by (docs/station_generation.md, "Tunnels"; M32.5, M32.18). Content,
## not code: assets/station_gen/tunnel_kit.tres. The pieces the builder lays them out from are the cadkit scene set
## `tunnel_kit` (M32.15); routing needs only these sizes and limits.
##
## A tunnel leaves each socket straight out of its port for [member port_run_m] (level for [member port_level_m]), then
## runs in straights and curves no
## tighter than [member turn_radius_m] ([TunnelRouter]). Its floor ramps no steeper than [member max_slope]; it may
## sink into the seabed (as far as [method sink] allows: deeper into soft sediment than into rock) and stands on
## stilts up to [member stilt_max_m] above it. Where no ramp can make the rise, a shaft takes it, never less than
## [member shaft_min_m] (a shorter ladder well looks wrong) and at most [member shaft_max_m].

## Width of a tunnel (m), its ribs included. Its centre line keeps half this, plus [member keep_out_m], from a structure
## (half this alone from the two it joins), and this plus [member keep_out_m] from another tunnel's.
@export var width_m: float = 3.1
## Clear water kept between a tunnel's side and a structure or another tunnel (m).
@export var keep_out_m: float = 1.0
## Straight run out of a port before the first curve (m): the collar and a little more.
@export var port_run_m: float = 2.0
## Level floor out of a port (m): through the collar, before any ramp. No more than [member port_run_m].
@export var port_level_m: float = 1.0
## Tightest curve (m, of the centre line). The inner wall's radius is this less half the width.
@export var turn_radius_m: float = 6.0
## Steepest ramp (rise over run): what a crew carrying a survivor can climb (#2310).
@export var max_slope: float = 0.15
## Lowest and tallest shaft (m): a ladder well where no ramp can make the rise.
@export var shaft_min_m: float = 3.0
@export var shaft_max_m: float = 10.0
## Length of straight a shaft takes (m), centred on it; the floor is level on each side.
@export var shaft_length_m: float = 3.0
## The slab under the floor (m): its underside is this far below the floor.
@export var slab_m: float = 0.4
## How far the tunnel's underside may sink below the ground (m): into soft sediment as deep as the sediment lies, up to
## [member sink_soft_m] (the concrete lower walls stand 1 m above the floor, so the glass stays clear), and into rock
## no more than [member sink_rock_m]. The late pads clear the ground inside it ([StationPads]).
@export var sink_soft_m: float = 1.2
@export var sink_rock_m: float = 0.2
## Floor height above the ground at the most (m), on stilts.
@export var stilt_max_m: float = 8.0
## How much longer than the link's [member CompoundRecipe.Link.max_length_m] the routed tunnel may be: siting holds
## the straight socket-to-socket distance to that length, and a route bends round what is in the way.
@export var detour_max: float = 1.5
## The search's straight step (m) and its price for turning, in metres of run per quarter turn.
@export var step_m: float = 1.0
@export var turn_cost_m: float = 4.0
## How far past the site's circle a route may wander (m).
@export var search_margin_m: float = 12.0
## Socket pairs tried per link, nearest first, before the link is given up.
@export var pair_tries: int = 9
## Search states one route may expand before it is given up: bounds the cost of a link that cannot be made.
@export var max_expansions: int = 20000


## Problems with the kit. Empty when fine.
func problems() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if turn_radius_m <= width_m * 0.5:
		out.append("turn radius %.1f m is no more than half the width" % turn_radius_m)
	if port_run_m < 1.0 or port_level_m < 0.0 or port_level_m > port_run_m or step_m <= 0.0 or turn_cost_m < 0.0:
		out.append("port run, port level, step or turn cost out of range")
	if shaft_length_m <= 0.0 or shaft_min_m <= 0.0 or shaft_min_m > shaft_max_m:
		out.append("shaft sizes out of range")
	if max_slope <= 0.0 or stilt_max_m <= 0.0 or sink_rock_m < 0.0 or sink_soft_m < sink_rock_m or slab_m <= 0.0 \
			or detour_max < 1.0:
		out.append("slope, stilts, sinking or detour out of range")
	if pair_tries < 1 or max_expansions < 1:
		out.append("pair tries and expansions must be counted from 1")
	return out


## How far the underside may sink below the ground (m) where [param sediment_m] of sediment lies over rock.
func sink(sediment_m: float) -> float:
	return clampf(sediment_m, sink_rock_m, sink_soft_m)


## The lowest floor allowed over ground at [param ground_y] with [param sediment_m] of sediment.
func floor_low(ground_y: float, sediment_m: float) -> float:
	return ground_y + slab_m - sink(sediment_m)


## A port's straight run long enough for a shaft to stand at the port: past the collar's level floor, a shaft's
## length (#2474).
func shaft_run_m() -> float:
	return maxf(port_run_m, port_level_m + shaft_length_m + 0.5)


## True when a tunnel [param length_m] long (socket to socket on plan) can make a rise of [param rise_m] (either
## way): by ramps alone, or by one shaft between [member shaft_min_m] and [member shaft_max_m] with ramps taking the
## rest. Between those, a rise too steep to ramp but too short for a shaft, it cannot.
func climbable(length_m: float, rise_m: float) -> bool:
	var run: float = maxf(0.0, length_m - 2.0 * port_level_m)
	var rise: float = absf(rise_m)
	if rise <= run * max_slope + 1e-3:
		return true
	var ramps: float = (run - shaft_length_m) * max_slope
	return ramps >= 0.0 and rise >= shaft_min_m - ramps - 1e-3 and rise <= shaft_max_m + ramps + 1e-3


## The highest floor allowed over ground at [param ground_y]: on the tallest stilts.
func floor_high(ground_y: float) -> float:
	return ground_y + stilt_max_m
