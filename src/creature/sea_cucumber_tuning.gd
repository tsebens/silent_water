class_name SeaCucumberTuning
extends Resource
## Every name and number that shapes how the sea cucumber moves. Tune here, not in code.

@export_group("Bones")
## Spine bone names: this format filled with the bone index, tail (0) to head.
@export var spine_bone_format: String = "spine%d"
@export var bone_count: int = 6

@export_group("Ripple")
## Ripple cycle (Hz): very slow.
@export var ripple_frequency: float = 0.06
## Peak cumulative lift (degrees, nose up) of the spine at each bone, tail first. Always lifts from rest, so the underside
## stays on or above Y=0.
@export var lift_deg: PackedFloat32Array = PackedFloat32Array([0.0, 2.0, 4.0, 5.0, 5.0, 4.0])
## Cycle fraction the wave lags from each bone to the next, so it travels from the tail toward the head.
@export var lag_per_bone: float = 0.12

@export_group("Creep")
## Creep speed (m/s) at intensity 1.
@export var creep_speed: float = 0.003
## Height (m) the whole body rides above rest at intensity 1, so skin blending between bones never dips below Y=0.
@export var floor_clearance: float = 0.001
