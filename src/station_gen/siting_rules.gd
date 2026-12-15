class_name SitingRules
extends Resource
## How structures are placed on the site (docs/station_generation.md, step 4). Content, not code:
## assets/station_gen/siting.tres.

@export_group("Search")
## Spacing of candidate centres around the site (m); a multiple of the 0.5 m grid.
@export var search_step_m: float = 4.0
## Spacing of ground samples under a footprint (m).
@export var sample_step_m: float = 4.0
## Clear ground kept between any two structures (m).
@export var gap_m: float = 4.0
## Attempts on each ladder rung, each with a fresh random stream.
@export var tries_per_rung: int = 6
## How many of a slot's best-scoring spots may be tried with the tunnel router before the slot fails: the first
## whose required tunnels route takes it (#2474).
@export var route_checks: int = 8
## The tunnel search's budget (states expanded) in those checks: a route that takes more is not worth waiting for
## there: a route the siter can use is nearly always a clear curve onto the far port, found at once, and a search
## that fails would run to the final routing's whole budget (#2474).
@export var route_check_expansions: int = 2500
## Weight of the seeded randomness against the score, so a site is not always laid out the same way.
@export var noise: float = 1.5
@export_group("Ground")
## A structure's underside sits level with the highest ground under its supported part. When the largest gap
## between the two is at most this (m), a pad is stamped under it to fill the gap and it stands on a slab;
## past it, it stands on stilts, up to the shell's [member StructureDef.stilt_max_m].
@export var slab_max_gap_m: float = 2.0
## Thickness of the slab on the pad (m): the floor stands this far above the highest ground.
@export var slab_m: float = 1.0
## Stilts lift the floor this far above the highest ground under them (m).
@export var stilt_clearance_m: float = 0.5
## A late pad (M32.4) is level this far past the structure's supported footprint (m)...
@export var pad_margin_m: float = 1.0
## ...and blends back to the natural ground over this distance (m). Under a structure on stilts the ground is only
## cut to below its floor, with the same blend.
@export var pad_blend_m: float = 6.0
## Ground counts as a drop when it is this far below the floor (m): under a cantilever's overhang, in front of a
## dock's collar, or ahead of an edge structure.
@export var drop_min_m: float = 4.0
## How far ahead of a structure's front the edge test looks (m).
@export var edge_look_m: float = 12.0
## A rise between two structures shelters one from the other when it stands this far above both floors (m).
@export var shelter_min_m: float = 3.0
@export_group("Dock")
## Clear water kept in front of a dock's collar for the sub's approach: length and width (m).
@export var approach_length_m: float = 16.0
@export var approach_width_m: float = 8.0
@export_group("Tunnels")
## The tunnel segment kit's sizes and limits the router builds from (M32.5).
@export var tunnel_kit: TunnelKit
@export_group("Score")
## Reward for each preferred site tag the ground gives.
@export var tag_weight: float = 4.0
## Penalty per metre of tunnel to the structures already placed.
@export var link_weight: float = 0.08
## Reward when the joined sockets face each other (cosine, -1 to 1).
@export var facing_weight: float = 1.0
## Reward when a dock's approach runs out over a drop: the sub comes in from open water.
@export var drop_weight: float = 4.0
## Reward for standing within reach of a preferred feature, and the penalty per metre short of it past that reach.
@export var feature_weight: float = 6.0
@export var feature_falloff: float = 0.1
## Penalty per metre from the site's centre.
@export var centre_weight: float = 0.02
## Per metre from the site's centre, for a structure that a slot still to place must keep apart from (or that must
## keep apart from one still to place): it goes out toward the edge and leaves the far side for the other (#2474).
@export var apart_edge_weight: float = 0.15
@export_group("Fallback")
## The structure placed alone on the ladder's last rung: a self-contained small station that fits any site the
## terrain gives.
@export var fallback_structure: StringName = &"compact_station"


## The tunnel kit, or the kit's defaults when none is set.
func kit() -> TunnelKit:
	return tunnel_kit if tunnel_kit != null else TunnelKit.new()
