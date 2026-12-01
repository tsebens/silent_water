class_name HoloContours
extends RefCounted
## The hologram's contour-line maths, in two gauges: major lines at a round
## world-metre interval and fainter, thinner minor lines at a fifth of it.
## `holo.gdshader` mirrors every function and constant here; change both
## together. Heights and intervals are in the same unit (display units in the
## shader, anything in the tests).

## Half-width of a major line, as a fraction of the major interval.
const MAJOR_WIDTH_FRAC: float = 0.08
## Minor lines are this fraction of a major line's width and strength.
const MINOR_WEIGHT: float = 0.5
## Minor lines closer than this many pixels apart fade out; below half of it they are gone.
const FADE_PIXELS: float = 2.0
## Stipple point radius, as a fraction of the point spacing.
const STIPPLE_RADIUS_FRAC: float = 0.1
## A stipple point is never drawn smaller than this many pixels in radius.
const STIPPLE_MIN_RADIUS_PX: float = 0.6
## Stipple points closer than this many pixels apart fade out; below half of it they are gone.
const STIPPLE_FADE_PIXELS: float = 6.0
## A fragment this fraction of the volume height below the base plane still draws, so flat ground
## exactly at the base (h == 0 within float error) is not clipped away.
const BASE_TOLERANCE_FRAC: float = 0.002


## Whether a fragment at height `h` above the base plane is kept by the base clip, in a volume `clip_height` tall.
static func above_base(h: float, clip_height: float) -> bool:
	return h >= -BASE_TOLERANCE_FRAC * clip_height


## Coverage (0..1) of a line of half-width `width` at `dist` from its centre.
static func line(dist: float, width: float) -> float:
	return 1.0 - smoothstep(0.0, width, dist)


## Distance from `h` to the nearest multiple of `spacing`.
static func dist_to_line(h: float, spacing: float) -> float:
	var f: float = h / spacing - floorf(h / spacing)
	return minf(f, 1.0 - f) * spacing


## Major line coverage, 0..1 (0 when `major` is not positive).
static func major_coverage(h: float, major: float) -> float:
	if major <= 0.0:
		return 0.0
	return line(dist_to_line(h, major), MAJOR_WIDTH_FRAC * major)


## 1 when minor lines are `px` pixels apart or more than FADE_PIXELS, 0 at half of it or closer.
static func pixel_fade(px: float) -> float:
	return clampf((px - FADE_PIXELS * 0.5) / (FADE_PIXELS * 0.5), 0.0, 1.0)


## Minor line coverage, 0..1: half a major line's width, gone where a major
## line is, faded by `px_spacing` (screen pixels between minor lines).
static func minor_coverage(h: float, major: float, minor: float, px_spacing: float) -> float:
	if minor <= 0.0:
		return 0.0
	var width: float = MINOR_WEIGHT * MAJOR_WIDTH_FRAC * major
	var cov: float = line(dist_to_line(h, minor), width)
	return cov * (1.0 - major_coverage(h, major)) * pixel_fade(px_spacing)


## Added alpha of both gauges at `h`; `strength` is the major lines'.
static func contour(h: float, major: float, minor: float, strength: float, px_spacing: float) -> float:
	return major_coverage(h, major) * strength + minor_coverage(h, major, minor, px_spacing) * strength * MINOR_WEIGHT


## Stipple point coverage at world position `pos` (x, z metres): points sit on an even grid of `spacing` metres,
## at cell centres. `px_world` is world metres per screen pixel. Zero when `on` is false, `spacing` or `strength` is
## not positive, or the points would be closer than STIPPLE_FADE_PIXELS / 2 pixels. Returns the added alpha.
static func stipple_coverage(pos: Vector2, on: bool, spacing: float, strength: float, px_world: float) -> float:
	if not on or spacing <= 0.0 or strength <= 0.0:
		return 0.0
	var w: float = maxf(px_world, 1e-7)
	var fade: float = clampf((spacing / w - STIPPLE_FADE_PIXELS * 0.5) / (STIPPLE_FADE_PIXELS * 0.5), 0.0, 1.0)
	var c: Vector2 = Vector2(pos.x / spacing - floorf(pos.x / spacing), pos.y / spacing - floorf(pos.y / spacing)) - Vector2(0.5, 0.5)
	var r: float = maxf(STIPPLE_RADIUS_FRAC * spacing, STIPPLE_MIN_RADIUS_PX * w)
	return (1.0 - smoothstep(0.5 * r, r, c.length() * spacing)) * fade * strength
