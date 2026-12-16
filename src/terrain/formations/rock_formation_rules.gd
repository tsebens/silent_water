class_name RockFormationRules
extends Resource
## Tunables for finding the cliff faces that carry a rock formation (M36.1, #2409), read by [RockFormations].
## The prototype these follow is `tools/cliff_spike/cliff4.py` (#2302); its names are given where they differ.

@export_group("Where")
## Off: no formations are found (the stage still runs and returns none).
@export var enabled: bool = true
## Ground steeper than this, on the 10 m grid, can carry a formation (the prototype's `steep_deg`).
@export_range(5.0, 80.0, 0.5) var steep_deg: float = 24.0
## A steep patch of fewer cells than this is left bare.
@export_range(1, 400) var min_cells: int = 6
## Off: steep ground near a chasm or tributary is left bare (as before M36.7).
@export var chasm_walls: bool = true
## A guide most of whose samples lie nearer a chasm or tributary footprint than this is a chasm wall (kind &"chasm":
## it takes the rim cap, [member rim]). Without [member chasm_walls], steep ground this near is left bare.
@export_range(0.0, 400.0, 5.0) var chasm_clear_m: float = 60.0
## Steep ground within this share of a seamount's radius beyond the radius is its flank, not dressed yet.
@export_range(0.0, 2.0, 0.05) var seamount_clear_frac: float = 0.3
## Steep ground nearer a placed site than its footprint plus this is left bare, so no rock stands over a pad.
@export_range(0.0, 300.0, 5.0) var pad_clear_m: float = 40.0

@export_group("Guide")
## The guide is the contour at the steep band's own local middle height, taken as the mean height of the steep
## ground within this radius. Keeps one long wall whose height changes along it as one line.
@export_range(10.0, 300.0, 5.0) var level_radius_m: float = 40.0
## A guide shorter than this is not dressed (the prototype's 60 m).
@export_range(10.0, 1000.0, 5.0) var min_length_m: float = 60.0
## A ring (a knob or a pit) smaller than this radius is not dressed: the carve runs deeper than the ring is wide and
## its blocks fan into the middle.
@export_range(0.0, 200.0, 5.0) var min_ring_radius_m: float = 40.0
## Spacing of the guide's samples.
@export_range(0.25, 5.0, 0.25) var guide_step_m: float = 1.0
## Gaussian smoothing of the guide, metres (the prototype's `guide_smooth`).
@export_range(0.0, 60.0, 0.5) var guide_smooth_m: float = 12.0
## Where a guide crosses itself, the loop between is cut out if it is shorter than this (a curl the contour makes
## round a knob). Longer loops are kept: they are real bends the carve trims where they meet.
@export_range(0.0, 500.0, 5.0) var max_curl_m: float = 80.0

@export_group("Band")
## How far out and back from the guide to look for the steep band's foot and top.
@export_range(10.0, 300.0, 5.0) var band_reach_m: float = 60.0
## Along the guide, the band is measured every this many metres and interpolated between.
@export_range(0.5, 20.0, 0.5) var band_step_m: float = 3.0
## Ground steeper than this, along a line out from the guide, belongs to the band (the prototype's 14 degrees).
@export_range(1.0, 60.0, 0.5) var band_deg: float = 14.0
## A flat longer than this below the guide ends the band; above it, half this.
@export_range(1.0, 40.0, 0.5) var band_gap_m: float = 8.0
## Gaussian smoothing of the foot and top heights along the guide, metres.
@export_range(0.0, 60.0, 0.5) var band_smooth_m: float = 15.0
## A formation whose median drop (top less foot) is less than this is not dressed.
@export_range(0.0, 200.0, 0.5) var min_drop_m: float = 8.0


@export_group("Rim")
## The rim cap of a chasm wall (and of every cliff, with [member rim_cliffs]): a few very large plates over its top,
## each about this share of the wall's median height across (the prototype's `RIM`); 0 for none.
@export_range(0.0, 1.5, 0.05) var rim_share: float = 0.5
## The bedding planes the cap's slab tops step by, metres.
@export_range(0.5, 12.0, 0.1) var rim_bed_m: float = 4.2
## Every cliff takes the rim cap, not only chasm walls (#2470).
@export var rim_cliffs: bool = true


@export_group("Cut")
## Off: the seabed is left as it was (the rock would stand on the old slope).
@export var cut: bool = true
## The carve the cut makes room for (its batter and its depth): null for the blend style.
@export var carve: RockCarveStyle = null


## Debug (spike #2484): drape the carve onto the land ([member RockCarveStyle.drape]) and draw each formation as its
## pieces' draped boxes ([RockBoxes]) instead of carved rock, to see how the boxes fit the terrain. The Terrain Lab
## shows it in the full build and the preview.
@export var drape_boxes: bool = false


## The carve style in use.
func carve_style() -> RockCarveStyle:
	var st: RockCarveStyle = carve if carve != null else RockCarveStyle.preset(&"blend")
	if drape_boxes:
		st = st.duplicate() as RockCarveStyle
		st.drape = true
		st.boxes = true
	return st
