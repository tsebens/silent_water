class_name WaterLight
extends RefCounted
## How the water takes light, per colour channel (#874). Mirrors water_light.gdshaderinc.
## `absorb` is the sun's path down to a lit surface (here used for the scatter colour); `K_VIEW_RGB` is the line-of-sight
## attenuation that the water pass (water_path.gd) applies over the length of water between eye and fragment.

## Height of one depth zone in metres; zones 0..3 absorb, the bottom of zone 3 is black (200 m).
const ZONE_HEIGHT_M: float = 50.0
const ABSORB_ZONES: float = 4.0
## Depth (m) at which `absorb` reaches exactly zero in every channel: the bottom of zone 3, where the light is gone.
const LIGHT_GONE_DEPTH_M: float = ABSORB_ZONES * ZONE_HEIGHT_M
## Sun-path absorption rates (1/m) per channel: red goes within zone 0, green through zones 1-2, blue lingers.
const K_ABSORB_RGB: Vector3 = Vector3(0.08, 0.025, 0.017)
## View-path attenuation rates (1/m) per channel; their mean is the approved fog density 0.018.
const K_VIEW_RGB: Vector3 = Vector3(0.034, 0.012, 0.008)


## Fraction of the surface light left at `depth_m` metres, per channel: 1 at the surface, exactly 0 at and below the
## bottom of zone 3. `strength` (the `water_absorb_strength` global, 1.0 in the game) reads the profile at depth * strength.
static func absorb(depth_m: float, strength: float = 1.0) -> Vector3:
	var zero_depth: float = LIGHT_GONE_DEPTH_M
	var scaled_m: float = depth_m * strength
	if scaled_m >= zero_depth:
		return Vector3.ZERO
	var d: float = maxf(scaled_m, 0.0)
	var out: Vector3 = Vector3.ZERO
	for i: int in 3:
		var k: float = K_ABSORB_RGB[i]
		var tail: float = exp(-k * zero_depth)
		out[i] = clampf((exp(-k * d) - tail) / (1.0 - tail), 0.0, 1.0)
	return out


## Transmission over `length_m` metres of water on the line of sight, per channel. `strength` is the
## `water_view_strength` global (1.0 in the game).
static func transmit(length_m: float, strength: float = 1.0) -> Vector3:
	var l: float = maxf(length_m, 0.0) * strength
	return Vector3(exp(-K_VIEW_RGB.x * l), exp(-K_VIEW_RGB.y * l), exp(-K_VIEW_RGB.z * l))
