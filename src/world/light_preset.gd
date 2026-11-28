class_name LightPreset
extends Resource
## A sky and surface-light preset (day or night). Tuned as a Resource, no code. It stores swatch names
## (docs/palette.md), not colours: the `*_color` properties look the swatch up, so a palette edit reaches it.

@export var preset_name: String = "day"
## Swatch for the background / sky colour at the surface (blended in over the ascent ramp).
@export var sky_swatch: StringName = &"env_teal"
## Swatch for the sun / moon light and the ambient and fog tint at the surface.
@export var light_swatch: StringName = &"light_work_white"
## Directional light energy at depth 0.
@export var sun_energy: float = 1.2
## Ambient light energy at depth 0 (below the ramp the scene's own ambient applies).
@export var ambient_energy: float = 0.7
## Swatches for the water surface seen from above and from below at the surface.
@export var surface_top_swatch: StringName = &"env_water"
@export var surface_under_swatch: StringName = &"env_teal"
## Angular radius of the sun disc in radians; 0 draws no disc (night has no moon).
@export var sun_disc_size: float = 0.045
## Strength of the glow around the disc (0 = none).
@export var sun_glow: float = 0.6
## Cloud cover 0..1 (0 = clear sky; night is 0).
@export_range(0.0, 1.0) var cloud_amount: float = 0.0
## Density (1/m) of the faint air haze the environment fog now draws, in the sky colour, at all times. The water
## itself is the post pass (water_path.gd).
@export var air_fog_density: float = 0.001
## Direction towards the sun / moon (need not be unit length).
@export var sun_direction: Vector3 = Vector3(0.4, 0.8, 0.45)

var sky_color: Color:
	get: return Palette.main().color(sky_swatch)
var light_color: Color:
	get: return Palette.main().color(light_swatch)
var surface_top_color: Color:
	get: return Palette.main().color(surface_top_swatch)
var surface_under_color: Color:
	get: return Palette.main().color(surface_under_swatch)
