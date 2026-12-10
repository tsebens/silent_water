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
## Weight of the seeded randomness against the score, so a site is not always laid out the same way.
@export var noise: float = 1.5
@export_group("Ground")
## Most relief a stamped pad may level (m). Past it, a slab cannot stand there.
@export var pad_max_relief_m: float = 8.0
## Stilts lift the floor this far above the highest ground under them (m).
@export var stilt_clearance_m: float = 0.5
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
@export_group("Score")
## Reward for each preferred site tag the ground gives.
@export var tag_weight: float = 4.0
## Penalty per metre of tunnel to the structures already placed.
@export var link_weight: float = 0.08
## Reward when the joined sockets face each other (cosine, -1 to 1).
@export var facing_weight: float = 1.0
## Penalty per metre from the site's centre.
@export var centre_weight: float = 0.02
@export_group("Fallback")
## The structure placed alone on the ladder's last rung: a self-contained small station that fits any site the
## terrain gives.
@export var fallback_structure: StringName = &"compact_station"
