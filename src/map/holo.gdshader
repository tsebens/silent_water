shader_type spatial;
// Hologram: translucent, additive, unlit. Clipped to the display volume (an
// elliptic cylinder standing on the projector), with glowing height contour
// lines and brighter edges where surfaces turn away from the viewer.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 holo_color : source_color = vec4(0.3, 0.85, 0.95, 1.0);
uniform float alpha = 0.18;
uniform float edge_boost = 0.5;
// Display volume in render space.
uniform vec3 clip_center = vec3(0.0);
uniform vec3 clip_up = vec3(0.0, 1.0, 0.0);
uniform vec3 clip_axis_x = vec3(1.0, 0.0, 0.0);
uniform float clip_rx = 0.5;
uniform float clip_rz = 0.5;
uniform float clip_height = 0.6;
// Flat edge of a D-shaped outline, in units of clip_rz (-1 = a full ellipse).
uniform float clip_flat_z = -1.0;
// 1 fades the top of the volume; 0 for a thin relief.
uniform float top_fade = 1.0;
// Contour lines in two gauges, intervals in display metres (0 = none). Major
// lines are full strength; minor lines are half as wide and half as strong,
// not drawn on a major line, and fade out when closer than ~2 px on screen.
// The maths mirrors src/map/holo_contours.gd (same constants); change both.
uniform float contour_major = 0.02;
uniform float contour_minor = 0.0;
// Display height of the contour datum: contours are measured from h + this.
uniform float contour_offset = 0.0;
uniform float contour_strength = 0.35;
// Stipple: a uniform field of small points on an even world-metre grid, drawn on the surface
// beside the contours. Points closer than ~3 px on screen fade out. The maths mirrors
// src/map/holo_contours.gd (stipple_coverage); change both.
uniform bool stipple_on = false;
uniform float stipple_spacing = 25.0;
uniform float stipple_strength = 0.5;
// Cut wall only (0 leaves every other surface untouched): a slightly brighter line where the wall meets the
// terrain. The mesh carries the wall's top height in UV.x (display metres, as h below); the line spans
// rim_width below it.
uniform float rim_strength = 0.0;
uniform float rim_width = 0.01;

const float MAJOR_WIDTH_FRAC = 0.08;
const float MINOR_WEIGHT = 0.5;
const float FADE_PIXELS = 2.0;
const float STIPPLE_RADIUS_FRAC = 0.1;
const float STIPPLE_MIN_RADIUS_PX = 0.6;
const float STIPPLE_FADE_PIXELS = 6.0;
// A fragment this fraction of the volume height below the base plane still draws, so flat ground
// exactly at the base (h == 0 within float error) is not clipped away.
const float BASE_TOLERANCE_FRAC = 0.002;

varying vec3 world_pos;
// Mesh-local x, z: the terrain mesh is built in world metres.
varying vec2 map_xz;
// Display height of the wall's top edge at this point (UV.x); only read when rim_strength > 0.
varying float wall_top;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	map_xz = VERTEX.xz;
	wall_top = UV.x;
}

void fragment() {
	vec3 d = world_pos - clip_center;
	float h = dot(d, clip_up);
	vec3 axis_z = normalize(cross(clip_axis_x, clip_up));
	float x = dot(d, clip_axis_x) / clip_rx;
	float z = dot(d, axis_z) / clip_rz;
	if (h < -BASE_TOLERANCE_FRAC * clip_height || h > clip_height || x * x + z * z > 1.0 || z < clip_flat_z) {
		discard;
	}
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = pow(1.0 - facing, 2.0) * edge_boost;
	float contour = 0.0;
	float ch = h + contour_offset;
	float major_cov = 0.0;
	if (contour_major > 0.0) {
		float f = fract(ch / contour_major);
		float dist = min(f, 1.0 - f) * contour_major;
		major_cov = 1.0 - smoothstep(0.0, MAJOR_WIDTH_FRAC * contour_major, dist);
		contour = major_cov * contour_strength;
	}
	if (contour_minor > 0.0) {
		float f = fract(ch / contour_minor);
		float dist = min(f, 1.0 - f) * contour_minor;
		float cov = 1.0 - smoothstep(0.0, MINOR_WEIGHT * MAJOR_WIDTH_FRAC * contour_major, dist);
		float px = contour_minor / max(fwidth(ch), 1e-7);
		float pfade = clamp((px - FADE_PIXELS * 0.5) / (FADE_PIXELS * 0.5), 0.0, 1.0);
		contour += cov * (1.0 - major_cov) * pfade * contour_strength * MINOR_WEIGHT;
	}
	if (stipple_on && stipple_spacing > 0.0) {
		float w = max(max(fwidth(map_xz.x), fwidth(map_xz.y)), 1e-7);
		float px = stipple_spacing / w;
		float sfade = clamp((px - STIPPLE_FADE_PIXELS * 0.5) / (STIPPLE_FADE_PIXELS * 0.5), 0.0, 1.0);
		vec2 c = fract(map_xz / stipple_spacing) - 0.5;
		float r = max(STIPPLE_RADIUS_FRAC * stipple_spacing, STIPPLE_MIN_RADIUS_PX * w);
		float sdist = length(c) * stipple_spacing;
		contour += (1.0 - smoothstep(0.5 * r, r, sdist)) * sfade * stipple_strength;
	}
	if (rim_strength > 0.0) {
		contour += smoothstep(wall_top - rim_width, wall_top, h) * rim_strength;
	}
	// Fade toward the top of the volume so the hologram reads as projected.
	float fade = 1.0 - top_fade * smoothstep(0.75, 1.0, h / clip_height);
	ALBEDO = holo_color.rgb;
	ALPHA = clamp((alpha + edge + contour) * fade, 0.0, 1.0);
}
