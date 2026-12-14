class_name TunnelKit
extends Resource
## The tunnel segment kit's sizes and limits (docs/station_generation.md, "Tunnels", M32.5): what the router may build
## a tunnel from. Content, not code: assets/station_gen/tunnel_kit.tres. The pieces themselves (straight runs, 45 and
## 90 degree bends, a stair or ladder shaft, stilts, the port collar) are #2457; routing needs only their sizes.
##
## A tunnel leaves each socket straight out of its port for [member port_run_m], then runs on the program's 0.5 m
## grid, turning only by 45 or 90 degrees. A bend piece is level and takes [member bend_setback_45_m] or
## [member bend_setback_90_m] of straight on each side of its corner, so two bends stand at least their two setbacks
## apart (and never closer than [member min_run_m]). Its floor ramps between the two ports' floors over the straights,
## no steeper than [member max_slope]; a shaft on a straight takes any rise left over, up to [member shaft_max_m]. It stands on stilts: its floor at least [member clearance_m] above the ground, or in a trench
## up to [member cut_max_m] deep, and at most [member stilt_max_m] above it.

## Width of a tunnel (m), its ribs included. Its centre line keeps half this, plus [member keep_out_m], from a structure (half this alone
## from the two it joins), and this plus [member keep_out_m] from another tunnel's.
@export var width_m: float = 3.1
## Clear water kept between a tunnel's side and a structure or another tunnel (m).
@export var keep_out_m: float = 1.0
## Straight run out of a port before the first bend (m): the collar's length. Longer than half the tunnel's width, so
## a bend never touches the structure's wall.
@export var port_run_m: float = 2.0
## Shortest straight between two bends (m), whatever their setbacks.
@export var min_run_m: float = 2.0
## Straight a bend piece takes on each side of its corner (m), 45 and 90 degrees: the tunnel's half width times the
## tangent of half the turn, from the kit's pieces (assets/models/facility_parts/tunnel_kit).
@export var bend_setback_45_m: float = 0.65
@export var bend_setback_90_m: float = 1.5
## Most bends in one tunnel.
@export var max_bends: int = 8
## Steepest ramp (rise over run): what a crew carrying a survivor can climb (#2310).
@export var max_slope: float = 0.15
## Tallest shaft (m): a ladder well where the ramp cannot make up the height.
@export var shaft_max_m: float = 10.0
## Lowest shaft (m): a smaller rise than the ramp leaves still gets a shaft this tall, the ramp taking less.
@export var shaft_min_m: float = 1.0
## Length of straight a shaft takes (m), centred on its waypoint; level on each side.
@export var shaft_length_m: float = 3.0
## Floor height above the ground at the least (m) and the most, on stilts.
@export var clearance_m: float = 0.5
@export var stilt_max_m: float = 8.0
## Deepest trench (m): ground standing up to this far above the clearance is cut away under the tunnel (the late
## pads cut it, [StationPads]).
@export var cut_max_m: float = 1.5
## How much longer than the link's [member CompoundRecipe.Link.max_length_m] the routed tunnel may be: siting holds
## the straight socket-to-socket distance to that length, and a route bends round what is in the way.
@export var detour_max: float = 1.5
## Search cost per bend, in metres of run: 45 and 90 degrees.
@export var bend_cost_45_m: float = 3.0
@export var bend_cost_90_m: float = 6.0
## How far past the site's circle a route may wander (m).
@export var search_margin_m: float = 12.0
## Socket pairs tried per link, nearest first, before the link is given up.
@export var pair_tries: int = 9
## Search states one route may expand before it is given up: bounds the cost of a link that cannot be made.
@export var max_expansions: int = 60000


## Problems with the kit. Empty when fine.
func problems() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for v: float in [port_run_m, min_run_m]:
		if not is_equal_approx(fposmod(v, StationProgram.GRID_M), 0.0):
			out.append("runs must be whole cells of the %.1f m program grid" % StationProgram.GRID_M)
	if port_run_m < bend_setback_90_m:
		out.append("port run %.1f m is shorter than a 90 degree bend's setback %.2f m" % [port_run_m, bend_setback_90_m])
	if bend_setback_45_m <= 0.0 or bend_setback_90_m < bend_setback_45_m or shaft_length_m <= 0.0 or shaft_min_m < 0.0 \
			or shaft_min_m > shaft_max_m:
		out.append("bend setbacks or shaft sizes out of range")
	if max_slope <= 0.0 or shaft_max_m < 0.0 or stilt_max_m <= clearance_m or cut_max_m < 0.0 or detour_max < 1.0 \
			or min_run_m < StationProgram.GRID_M:
		out.append("slope, shaft, stilts or minimum run out of range")
	if pair_tries < 1 or max_bends < 0:
		out.append("pair tries and bends must be counted from 1 and 0")
	return out


## Straight a bend of [param octants] eighths of a turn (1 or 2) takes on each side of its corner (m); 0 for none.
func setback(octants: int) -> float:
	return [0.0, bend_setback_45_m, bend_setback_90_m][clampi(octants, 0, 2)]


## Shortest straight (m) before a bend of [param octants] after another bend, whichever: the larger setback plus its
## own, and at least [member min_run_m].
func run_before(octants: int) -> float:
	return maxf(min_run_m, bend_setback_90_m + setback(octants))
