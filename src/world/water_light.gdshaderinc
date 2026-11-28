// Water absorption shared by the world shaders. Mirrors water_light.gd; tests/unit/test_water_light.gd checks the numbers match.
const float ZONE_HEIGHT_M = 50.0;
const float ABSORB_ZONES = 4.0;
// Sun-path absorption rates (1/m) per channel, cut to zero at ABSORB_ZONES * ZONE_HEIGHT_M.
const vec3 K_ABSORB_RGB = vec3(0.08, 0.025, 0.017);
// View-path attenuation (1/m) per channel; the mean is the approved fog density 0.018.
const vec3 K_VIEW_RGB = vec3(0.034, 0.012, 0.008);

// Fraction of the surface light left at depth_m, per channel.
vec3 absorb(float depth_m) {
	float zero_depth = ABSORB_ZONES * ZONE_HEIGHT_M;
	vec3 tail = exp(-K_ABSORB_RGB * zero_depth);
	vec3 a = (exp(-K_ABSORB_RGB * max(depth_m, 0.0)) - tail) / (vec3(1.0) - tail);
	return depth_m >= zero_depth ? vec3(0.0) : clamp(a, vec3(0.0), vec3(1.0));
}
