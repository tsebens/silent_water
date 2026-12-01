shader_type spatial;
// Marine snow anchored in world space. Every flake has a fixed base position in
// a box_size cube; wrapping by the sub's world position keeps a full cube of
// flakes around the sub while each flake stays put in the world.
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://src/world/water_light.gdshaderinc"

uniform vec3 sub_pos = vec3(0.0);
uniform float box_size = 24.0;
uniform float flake_size = 0.035;
uniform float fall_speed = 0.04;
// Hull volume (sub-local) where no flakes may appear, and the sub's rotation.
uniform mat3 sub_basis_inv = mat3(1.0);
uniform vec3 hull_center = vec3(0.0, 0.98, 0.0);
uniform vec3 hull_half_extents = vec3(2.1, 2.1, 5.1);
// World height of the rendered water surface; depth is measured down from it.
uniform float surface_y = 0.0;
// Depth at which density is full (the light-gone depth), and the curve exponent (mirror OceanSurface.snow_density).
uniform float peak_depth = 200.0;
uniform float curve_power = 2.0;
// Density scale applied at every depth (mirror OceanSurface.SNOW_DENSITY_SCALE).
uniform float density_scale = 0.6666667;
uniform vec4 flake_color : source_color = vec4(0.75, 0.78, 0.72, 1.0);

varying float edge_fade;
varying vec3 flake_r;

void vertex() {
	vec3 base = VERTEX;
	float jitter = fract(sin(dot(base.xz, vec2(12.9898, 78.233))) * 43758.5453);
	base.y -= TIME * fall_speed * (0.5 + jitter);
	base.x += sin(TIME * 0.1 + jitter * 6.28) * 0.15;
	// Node sits at sub_pos, so node-local = flake world position - sub_pos.
	vec3 local = mod(base - sub_pos, box_size) - box_size * 0.5;
	// Skip flakes inside the hull: move them outside the clip volume.
	vec3 in_sub = sub_basis_inv * local - hull_center;
	// Each flake's stable threshold (COLOR.r) against the density at its own depth.
	float depth = surface_y - (local.y + sub_pos.y);
	float density = density_scale * pow(clamp(depth / peak_depth, 0.0, 1.0), curve_power);
	if (depth <= 0.0 || density <= COLOR.r || all(lessThan(abs(in_sub), hull_half_extents))) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
		edge_fade = 0.0;
	} else {
		flake_r = (MODEL_MATRIX * vec4(local, 1.0)).xyz;
		vec4 view_center = MODELVIEW_MATRIX * vec4(local, 1.0);
		view_center.xy += (UV - 0.5) * flake_size * (0.6 + jitter);
		POSITION = PROJECTION_MATRIX * view_center;
		float edge = max(max(abs(local.x), abs(local.y)), abs(local.z)) / (box_size * 0.5);
		edge_fade = 1.0 - smoothstep(0.75, 1.0, edge);
	}
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	ALBEDO = flake_color.rgb;
	// Drawn after the water pass, so the flake attenuates itself over the water between it and the eye. No glow:
	// only light that reaches the flake (the sun near the surface, the headlights at depth) shows it.
	vec3 cam_r = INV_VIEW_MATRIX[3].xyz;
	ALBEDO *= view_transmit(cam_r, flake_r, hull_center, hull_half_extents);
	ALPHA = edge_fade * clamp(1.0 - d, 0.0, 1.0) * flake_color.a;
	ROUGHNESS = 1.0;
	// Billboards have no mesh normals; face the camera so lights reach them. No transmitted-light term: a constant
	// one lit flakes from ambient light alone, so they read as emitters in the dark.
	NORMAL = vec3(0.0, 0.0, 1.0);
}
