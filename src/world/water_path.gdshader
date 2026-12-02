shader_type spatial;
// Water between the eye and the world: per-channel Beer-Lambert absorption over the part of each pixel's line of sight
// that is below the drawn waterline and outside the hull. Output is colour * T + scatter * (1 - T). A full-screen quad
// drawn first in the transparent pass; mirrored by water_path.gd (the tests check that file).
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, blend_mix;

#include "res://src/world/water_light.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_nearest;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
// Sub pose in the world: world = sub_basis * render + sub_origin.
uniform mat3 sub_basis = mat3(1.0);
uniform vec3 sub_origin = vec3(0.0);
// World height of the drawn waterline.
uniform float surface_y = 0.0;
// Hull volume in render space (the interior is still).
uniform vec3 hull_center = vec3(0.0);
uniform vec3 hull_half_extents = vec3(2.0, 2.0, 5.0);
// Water lit by the active preset at the surface (before absorb(camera depth)).
uniform vec3 scatter_base = vec3(0.1, 0.3, 0.4);
// Length given to the line of sight of a sky pixel.
uniform float sky_distance = 2000.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec3 col = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	float depth = texture(depth_tex, SCREEN_UV).x;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
	vec4 v = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec3 vpos = v.xyz / v.w;
	vec3 dir = normalize(vpos);
	bool sky = depth <= 0.000001;
	float total = sky ? sky_distance : length(vpos);
	vec3 frag_view = dir * total;
	vec3 cam_r = INV_VIEW_MATRIX[3].xyz;
	vec3 frag_r = (INV_VIEW_MATRIX * vec4(frag_view, 1.0)).xyz;
	vec3 cam_w = sub_basis * cam_r + sub_origin;
	vec3 frag_w = sub_basis * frag_r + sub_origin;

	// Water interval along the segment, t in [0, 1].
	float y0 = cam_w.y - surface_y;
	float y1 = frag_w.y - surface_y;
	float wa = 0.0;
	float wb = 0.0;
	if (y0 < 0.0 && y1 < 0.0) {
		wb = 1.0;
	} else if (y0 < 0.0 != y1 < 0.0) {
		float tc = y0 / (y0 - y1);
		if (y0 < 0.0) {
			wb = tc;
		} else {
			wa = tc;
			wb = 1.0;
		}
	}
	// Hull interval (slab test against the render-space box).
	vec3 o = cam_r - hull_center;
	vec3 d = frag_r - cam_r;
	float ba = 0.0;
	float bb = 1.0;
	for (int i = 0; i < 3; i++) {
		if (abs(d[i]) < 0.000001) {
			if (abs(o[i]) >= hull_half_extents[i]) {
				bb = -1.0;
			}
		} else {
			float t1 = (-hull_half_extents[i] - o[i]) / d[i];
			float t2 = (hull_half_extents[i] - o[i]) / d[i];
			ba = max(ba, min(t1, t2));
			bb = min(bb, max(t1, t2));
		}
	}
	float overlap = bb > ba ? max(0.0, min(wb, bb) - max(wa, ba)) : 0.0;
	float len = total * max((wb - wa) - overlap, 0.0);

	vec3 t = exp(-K_VIEW_RGB * water_view_strength * len);
	float cam_depth = max(-cam_w.y, 0.0);
	if (sky && y0 < 0.0) {
		// Sky pixels seen from underwater carry the sky's light, absorbed down to the camera's depth.
		col *= absorb(cam_depth);
	}
	vec3 scatter = scatter_base * absorb(cam_depth);
	ALBEDO = col * t + scatter * (vec3(1.0) - t);
	ALPHA = 1.0;
}
