class_name TerrainLabWaterSettings
extends RefCounted
## How strongly the preview draws the water's fog and depth darkening, as fractions of the game's full values (#1968).
## The game leaves the two globals at 1.0; only the preview lowers them, to the Lab defaults below.

const FOG_DEFAULT: float = 0.05
const DARKEN_DEFAULT: float = 0.10
const STEP: float = 0.05

## Fraction of the view path's attenuation (`water_view_strength`).
var fog: float = FOG_DEFAULT
## Fraction of the sun path's absorption (`water_absorb_strength`).
var darken: float = DARKEN_DEFAULT


## True while at the Lab defaults.
func is_lab() -> bool:
	return is_equal_approx(fog, FOG_DEFAULT) and is_equal_approx(darken, DARKEN_DEFAULT)


## Swaps between the Lab defaults and the game's full values (100 % and 100 %). Anything else goes to the Lab defaults.
func cycle() -> void:
	if is_lab():
		fog = 1.0
		darken = 1.0
	else:
		fog = FOG_DEFAULT
		darken = DARKEN_DEFAULT


func step_fog(direction: int) -> void:
	fog = clampf(snappedf(fog + STEP * direction, STEP), 0.0, 1.0)


func step_darken(direction: int) -> void:
	darken = clampf(snappedf(darken + STEP * direction, STEP), 0.0, 1.0)


## Writes both values to the shader globals.
func apply() -> void:
	RenderingServer.global_shader_parameter_set(&"water_view_strength", fog)
	RenderingServer.global_shader_parameter_set(&"water_absorb_strength", darken)


func summary() -> String:
	return "fog %d%%, darkening %d%%" % [roundi(fog * 100.0), roundi(darken * 100.0)]
