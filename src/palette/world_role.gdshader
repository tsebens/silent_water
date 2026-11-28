shader_type spatial;
// A world role's surface (docs/palette.md): what Godot's "Convert to ShaderMaterial" gives for the equivalent
// StandardMaterial3D, plus the water's absorption of the sun (#875). Directional light is scaled by absorb(depth of the
// fragment); spot and omni lights are not. Environment ambient is off and replaced by the preset's ambient colour times
// absorb(depth). The two markers below are filled in by WorldRoleMaterial (double sided, translucent).
render_mode ambient_light_disabled, specular_schlick_ggx; // RENDER_MODES

#include "res://src/world/water_light.gdshaderinc"

// The world's y row of the sub pose, so a vertex in render space gets its world height: y_world = dot(xyz, p) + w.
global uniform vec4 world_depth_row;
// The active preset's ambient colour at the surface (colour times energy).
global uniform vec3 world_ambient;

uniform vec4 albedo : source_color = vec4(1.0);
uniform vec4 stripe_albedo : source_color = vec4(1.0);
uniform float stripe_period = 0.0; // metres for one full stripe pair; 0 = no stripes
uniform bool vertex_colors = false;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.5;
uniform bool emissive = false;
uniform vec4 emission : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 1.0;
uniform float opacity = 1.0;

varying float depth_m;
varying vec3 stripe_pos;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	depth_m = -(dot(world_depth_row.xyz, p) + world_depth_row.w);
	stripe_pos = p;
}

void fragment() {
	vec4 base = albedo;
	if (vertex_colors) {
		base *= COLOR;
	}
	if (stripe_period > 0.0) {
		float s = fract((stripe_pos.x + stripe_pos.y + stripe_pos.z) / stripe_period);
		base = s < 0.5 ? albedo : stripe_albedo;
	}
	ALBEDO = base.rgb;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	SPECULAR = specular;
	if (emissive) {
		EMISSION = emission.rgb * emission_energy;
	}
	// Ambient is the preset's, absorbed like the sun, and so gone at depth.
	EMISSION += ALBEDO * world_ambient * absorb(depth_m) * (1.0 - METALLIC);
	// ALPHA_HOOK
}

void light() {
	// Only the sun's path crosses the water (#875): spot and omni lights are near the fragment and are not absorbed.
	vec3 path = LIGHT_IS_DIRECTIONAL ? absorb(depth_m) : vec3(1.0);
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * path * ATTENUATION * ndl / PI * (1.0 - METALLIC);
	vec3 h = normalize(LIGHT + VIEW);
	float shininess = pow(2.0, (1.0 - ROUGHNESS) * 9.0 + 1.0);
	SPECULAR_LIGHT += LIGHT_COLOR * path * ATTENUATION * SPECULAR_AMOUNT * ndl
		* pow(max(dot(NORMAL, h), 0.0), shininess) * (shininess + 8.0) / (8.0 * PI);
}
