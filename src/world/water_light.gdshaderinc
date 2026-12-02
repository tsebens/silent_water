// Water absorption shared by the world shaders. Mirrors water_light.gd; tests/unit/test_water_light.gd checks the numbers match.
const float ZONE_HEIGHT_M = 50.0;
const float ABSORB_ZONES = 4.0;
// Sun-path absorption rates (1/m) per channel, cut to zero at ABSORB_ZONES * ZONE_HEIGHT_M.
const vec3 K_ABSORB_RGB = vec3(0.08, 0.025, 0.017);
// View-path attenuation (1/m) per channel; the mean is the approved fog density 0.018.
const vec3 K_VIEW_RGB = vec3(0.034, 0.012, 0.008);

// Scales on the water's effect, 1.0 in the game. Only the Terrain Lab preview lowers them: absorb() reads the profile at
// depth * water_absorb_strength (the exponent scales and the light-gone depth stretches with it), the view path's
// K_VIEW_RGB is multiplied by water_view_strength. Mirrored by WaterLight's optional strength arguments.
global uniform float water_absorb_strength;
global uniform float water_view_strength;

// Fraction of the surface light left at depth_m, per channel.
vec3 absorb(float depth_m) {
	depth_m *= water_absorb_strength;
	float zero_depth = ABSORB_ZONES * ZONE_HEIGHT_M;
	vec3 tail = exp(-K_ABSORB_RGB * zero_depth);
	vec3 a = (exp(-K_ABSORB_RGB * max(depth_m, 0.0)) - tail) / (vec3(1.0) - tail);
	return depth_m >= zero_depth ? vec3(0.0) : clamp(a, vec3(0.0), vec3(1.0));
}

// The world's y row of the sub pose, so a point in render space gets its world height: y_world = dot(xyz, p) + w.
global uniform vec4 world_depth_row;
// World height of the drawn waterline, and the water's own colour at the surface (before absorb(camera depth)).
global uniform float water_surface_y;
global uniform vec3 water_scatter_base;

// Length (m) of the line of sight from cam_r to frag_r (render space) that is below the drawn waterline and outside the
// hull box. Mirrors WaterPath.water_length; water_path.gdshader does the same in world space. Transparent surfaces
// drawn after the water pass use this to attenuate themselves (view_transmit).
float view_water_length(vec3 cam_r, vec3 frag_r, vec3 hull_center, vec3 hull_half) {
	float total = distance(cam_r, frag_r);
	float y0 = dot(world_depth_row.xyz, cam_r) + world_depth_row.w - water_surface_y;
	float y1 = dot(world_depth_row.xyz, frag_r) + world_depth_row.w - water_surface_y;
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
	vec3 o = cam_r - hull_center;
	vec3 d = frag_r - cam_r;
	float ba = 0.0;
	float bb = 1.0;
	for (int i = 0; i < 3; i++) {
		if (abs(d[i]) < 0.000001) {
			if (abs(o[i]) >= hull_half[i]) {
				bb = -1.0;
			}
		} else {
			float t1 = (-hull_half[i] - o[i]) / d[i];
			float t2 = (hull_half[i] - o[i]) / d[i];
			ba = max(ba, min(t1, t2));
			bb = min(bb, max(t1, t2));
		}
	}
	float overlap = bb > ba ? max(0.0, min(wb, bb) - max(wa, ba)) : 0.0;
	return total * max((wb - wa) - overlap, 0.0);
}

// Per-channel transmission over the water between the camera and a fragment.
vec3 view_transmit(vec3 cam_r, vec3 frag_r, vec3 hull_center, vec3 hull_half) {
	return exp(-K_VIEW_RGB * water_view_strength * view_water_length(cam_r, frag_r, hull_center, hull_half));
}

// Depth (m) of the camera below the world's zero height (0 above it).
float camera_depth(vec3 cam_r) {
	return max(-(dot(world_depth_row.xyz, cam_r) + world_depth_row.w), 0.0);
}

// The water's own colour seen from the camera: the surface preset's water, absorbed down to the camera's depth.
vec3 view_scatter(vec3 cam_r) {
	return water_scatter_base * absorb(camera_depth(cam_r));
}
