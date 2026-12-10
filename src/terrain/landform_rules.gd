class_name LandformRules
extends Resource
## Macro landform parameters (stage 1). Defaults are the prototype's constants.

@export_group("Base field")
@export var warp_wavelength_m: float = 1500.0
@export var warp_amount_m: float = 300.0
@export var field_wavelength_m: float = 1400.0
@export var field_octaves: int = 4
@export var level_share_concentration: float = 6.0
@export var tilt_range: Vector2 = Vector2(0.04, 0.12)
## Soft clamp radius at the preset's shallow and deep limits (m).
@export var clamp_blend_m: float = 15.0
@export_group("Natural shallows (prototype, #2311)")
## Share of the map given to a shallow terrace, the top step of the base field's staircase. 0 turns it off and
## leaves the map bit-identical.
@export_range(0.0, 0.3) var shallow_terrace_share: float = 0.0
## Depth of the shallow terrace below the surface (m).
@export var shallow_terrace_depth_m: Vector2 = Vector2(12.0, 30.0)
## Share of the map the rise into the shallow terrace takes, just below the terrace's own share. 0 uses the same
## narrow rim as the other steps (a scarp); 0.08 or so makes the shallows a long ramp out of the terrace below.
## About a third of the ramp ends up shallow too.
@export_range(0.0, 0.4) var shallow_ramp_share: float = 0.0
## No ground of the base field rises above this depth (m) when a shallow terrace is on.
@export var shallow_ceiling_m: float = 5.0
## A grade across the map: the base field is biased along one direction before it is cut into terraces, so one
## side holds the high steps and the other the deep ones. Strength range in field units (the field spans 0 to 1);
## (0, 0) turns it off.
@export var grade_strength: Vector2 = Vector2.ZERO
## A headland: a tongue of high ground entering from one edge. Strength in field units; 0 turns it off.
@export var headland_strength: float = 0.0
## Its length as a share of the map's shorter side, and its half-width (m).
@export var headland_length_frac: Vector2 = Vector2(0.5, 0.9)
@export var headland_half_width_m: Vector2 = Vector2(220.0, 380.0)
@export_group("Scarps")
@export var scarp_count: Vector2i = Vector2i(1, 2)
@export var scarp_step_range: Vector2 = Vector2(0.2, 0.4)
@export var scarp_blend_m: float = 45.0
@export var scarp_segment_m: float = 420.0
@export_group("Seamounts")
@export var seamount_count: Vector2i = Vector2i(1, 2)
@export var seamount_radius_m: Vector2 = Vector2(260.0, 460.0)
## Height as a share of the depth span.
@export var seamount_height_frac: Vector2 = Vector2(0.45, 0.7)
@export var seamount_crater_chance: float = 0.35
@export_group("Banks")
## Flat-topped shallow banks, 0 disables them. Drawn from their own random stream, so the other forms do not move.
@export var bank_count: Vector2i = Vector2i(1, 3)
## Depth of the bank top below the surface (m), 5 to 50.
@export var bank_top_depth_m: Vector2 = Vector2(5.0, 50.0)
@export var bank_radius_m: Vector2 = Vector2(180.0, 320.0)
## Share of the radius the steep flank takes, measured inward from the edge.
@export_range(0.05, 0.6) var bank_edge_frac: float = 0.28
## Softness of the knee where the flank meets the slope (0 sharp, 1 as soft as the flank).
@export_range(0.0, 1.0) var bank_knee: float = 0.35
## Edge wobble as a share of the radius.
@export var bank_edge_noise: float = 0.12
## Smooth-max radius of the press-up (m).
@export var bank_blend_m: float = 4.0
@export_group("Chasms")
## Maps above this area (km2) get a second chasm.
@export var second_chasm_area_km2: float = 3.5
@export var chasm_half_width_m: Vector2 = Vector2(90.0, 170.0)
@export var chasm_depth_frac: Vector2 = Vector2(0.35, 0.6)
@export var chasm_segment_m: float = 380.0
@export var tributary_count: Vector2i = Vector2i(1, 2)
@export var tributary_width_scale: float = 0.5
@export var tributary_depth_scale: float = 0.55
@export var chasm_blend_m: float = 10.0
@export_group("Pits")
@export var pit_count: Vector2i = Vector2i(2, 4)
@export var pit_radius_m: Vector2 = Vector2(70.0, 160.0)
@export var pit_depth_frac: Vector2 = Vector2(0.18, 0.4)
@export var pit_blend_m: float = 8.0
## Landforms keep this far from the map edge when placed (m).
@export var edge_margin_m: float = 150.0
