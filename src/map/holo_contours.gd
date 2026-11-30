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
