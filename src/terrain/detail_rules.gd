class_name DetailRules
extends Resource
## Detail tile parameters (stage 8). Defaults are the prototype's DetailParams (tools/terrain_sketch/terrain_sketch/detail.py).

@export_group("Materials")
## Slope (degrees) over which ground turns from sediment to rock.
@export var rock_slope_lo_deg: float = 24.0
@export var rock_slope_hi_deg: float = 38.0
@export_group("Rock")
@export var crag_amp: float = 7.0
@export var crag_wavelength: float = 55.0
## Strata band height on cliffs (m).
@export var strata_height: float = 10.0
@export var strata_strength: float = 0.5
@export_group("Surface")
## General unevenness (m), a little over half as strong on sediment.
@export var rugosity_amp: float = 2.5
@export var scree_amp: float = 1.6
@export var ripple_amp: float = 0.8
@export var ripple_wavelength: float = 22.0
@export_group("Slump")
@export var talus_deg: float = 42.0
@export var slump_iterations: int = 3
@export var slump_rate: float = 0.1
@export_group("Boulders and pads")
@export var boulders_per_km2: float = 260.0
@export var boulder_size_m: float = 2.5
## A pad's blend reaches natural ground at this multiple of its footprint radius.
@export var pad_falloff: float = 1.6
