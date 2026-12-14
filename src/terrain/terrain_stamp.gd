class_name TerrainStamp
extends RefCounted
## A late change to the detail ground over a rectangle: a small level pad under a structure, made after siting
## (docs/station_generation.md, "Meeting the ground", M32.4). The terrain never knows what a structure is: it sees a
## rectangle, a level and whether to fill.
##
## Inside [member rect] the ground is set to [member level], or with [member fill] false only cut down to it (the
## ground under a structure on stilts, kept below its floor). Past the rectangle it blends back to natural ground over
## [member blend_m]. Stamps are made from the synced station program, so every peer stamps the same ground.

## World rectangle (x, z) the ground is held at the level over.
var rect: Rect2 = Rect2()
## World y of the ground inside the rectangle.
var level: float = 0.0
## True: cut and fill to the level (a pad). False: only cut ground above it.
var fill: bool = true
## Distance (m) past the rectangle over which the ground blends back to natural.
var blend_m: float = 6.0


static func make(stamp_rect: Rect2, stamp_level: float, stamp_fill: bool, stamp_blend_m: float) -> TerrainStamp:
	var s: TerrainStamp = TerrainStamp.new()
	s.rect = stamp_rect
	s.level = stamp_level
	s.fill = stamp_fill
	s.blend_m = stamp_blend_m
	return s


## The rectangle grown by the blend: outside it the stamp changes nothing.
func reach() -> Rect2:
	return rect.grow(blend_m)


## The stamp's weight at world (x, z): 1 inside the rectangle, easing to 0 at the edge of its blend.
func weight(x: float, z: float) -> float:
	var dx: float = maxf(maxf(rect.position.x - x, x - rect.end.x), 0.0)
	var dz: float = maxf(maxf(rect.position.y - z, z - rect.end.y), 0.0)
	var d: float = sqrt(dx * dx + dz * dz)
	if d <= 0.0:
		return 1.0
	if d >= blend_m:
		return 0.0
	return 1.0 - smoothstep(0.0, blend_m, d)


## [param h] with the stamp applied at world (x, z).
func apply(x: float, z: float, h: float) -> float:
	var w: float = weight(x, z)
	if w <= 0.0 or (not fill and h <= level):
		return h
	return h + (level - h) * w
