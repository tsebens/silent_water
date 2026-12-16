@tool
class_name DepthBands
extends Resource
## The four named depth bands for life and later missions. Boundaries widen with depth (about 3.3x the previous one);
## the last band runs from its start to the deepest ground, which the caller reads from the terrain.
## Lighting does not use these: the light curve stays in metres in WaterLight.

## Band names, shallowest first. One more than [member boundaries_m].
@export var names: Array[StringName] = [&"sunlit", &"twilight", &"dim", &"dark"]
## Depth (m) where each band after the first begins.
@export var boundaries_m: Array[float] = [30.0, 100.0, 300.0]


## Name of the band holding [param depth_m]. A boundary belongs to the deeper band. Depths above 0 are in the first
## band; depths below the floor are in the last.
func band_of(depth_m: float) -> StringName:
	var i: int = 0
	while i < boundaries_m.size() and depth_m >= boundaries_m[i]:
		i += 1
	return names[i]


## Depth range (x = top, y = bottom) of [param band] in metres. The last band ends at [param deepest_m], the deepest
## ground read from the terrain (never shallower than the band's top). Returns (-1, -1) for an unknown band.
func range_of(band: StringName, deepest_m: float) -> Vector2:
	var i: int = names.find(band)
	if i < 0:
		return Vector2(-1.0, -1.0)
	var top: float = 0.0 if i == 0 else boundaries_m[i - 1]
	var bottom: float = deepest_m if i == names.size() - 1 else boundaries_m[i]
	return Vector2(top, maxf(bottom, top))
