class_name ErosionRules
extends Resource
## Macro erosion parameters (stage 3). Defaults are the prototype's constants (run_macro_erosion and the
## defaults of the functions it calls).

@export_group("Incision")
@export var incise_iterations: int = 6
@export var incise_k: float = 0.018
@export var incise_m: float = 0.5
@export var incise_n: float = 1.0
@export var incise_max_cut_m: float = 6.0
@export_group("Slump")
@export var talus_deg: float = 38.0
@export var slump_iterations: int = 4
@export var final_talus_deg: float = 40.0
@export var final_slump_iterations: int = 2
@export var slump_rate: float = 0.12
@export_group("Sediment routing")
@export var sediment_iterations: int = 10
@export var sediment_capacity_k: float = 0.25
@export var erode_rate: float = 0.25
@export var deposit_rate: float = 0.35
@export var sediment_max_cut_m: float = 4.0
@export var sediment_steep_deg: float = 22.0
@export var deposit_spread: float = 1.5
@export_group("Fans")
@export var fan_steep_deg: float = 16.0
@export var fan_flat_deg: float = 7.0
@export var fan_min_acc: float = 150.0
@export var fan_max: int = 18
@export var fan_apex_frac: float = 0.045
@export var fan_radius_k: float = 9.0
@export var fan_spread_deg: float = 55.0
@export var fan_radius_range_m: Vector2 = Vector2(80.0, 420.0)
@export_group("Ponds")
@export var pond_leave_m: float = 2.0
@export var pond_max_fill_m: float = 25.0
@export var pond_fill_frac: float = 0.3
@export var pond_min_cells: int = 12
@export_group("Mudflats")
@export var mudflat_flat_deg: float = 3.5
@export var mudflat_iterations: int = 18
@export var mudflat_strength: float = 0.65
@export var mudflat_basin_sigma: float = 4.0
