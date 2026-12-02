shader_type spatial;
// The rock surface (#1880): one of the three rock swatches as the base, lightened and worn along convex edges, darkened
// in crevices (with a little pale silt or lichen mottling there), from the rock build's vertex data (COLOR.r edge wear,
// COLOR.g crevice depth, COLOR.b per-rock seed, #1879). Grain and mottling are 3D value noise of world position over two
// octaves at different scales: no UVs, no texture, so no visible repeat on a large rock. Single pass, no texture reads.
// A world role like vent.gdshader: directional light is absorbed by depth, ambient comes from the preset. Never emits.
// All colours are uniforms set from palette swatches by RockMaterial.
render_mode ambient_light_disabled, specular_schlick_ggx;

#include "res://src/world/water_light.gdshaderinc"

global uniform vec3 world_ambient;

uniform vec3 tint_base : source_color;
uniform vec3 tint_worn : source_color;
uniform vec3 tint_crevice : source_color;
// Metres per cell of the coarse and the fine octave.
uniform float coarse_m = 3.2;
uniform float fine_m = 0.35;
uniform float wear_gain : hint_range(0.0, 2.0) = 1.0;
uniform float crevice_gain : hint_range(0.0, 2.0) = 1.0;
uniform float silt_amount : hint_range(0.0, 1.0) = 0.35;
uniform float grain_strength : hint_range(0.0, 1.0) = 0.35;
uniform float roughness : hint_range(0.0, 1.0) = 0.95;

varying float depth_m;
varying vec3 w_pos;
varying vec4 rock_data;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float x0 = mix(hash13(i), hash13(i + vec3(1.0, 0.0, 0.0)), f.x);
	float x1 = mix(hash13(i + vec3(0.0, 1.0, 0.0)), hash13(i + vec3(1.0, 1.0, 0.0)), f.x);
	float x2 = mix(hash13(i + vec3(0.0, 0.0, 1.0)), hash13(i + vec3(1.0, 0.0, 1.0)), f.x);
	float x3 = mix(hash13(i + vec3(0.0, 1.0, 1.0)), hash13(i + vec3(1.0, 1.0, 1.0)), f.x);
	return mix(mix(x0, x1, f.y), mix(x2, x3, f.y), f.z);
}

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	depth_m = -(dot(world_depth_row.xyz, p) + world_depth_row.w);
	w_pos = p;
	rock_data = COLOR;
}

void fragment() {
	// The per-rock seed shifts the noise so neighbouring rocks of one variant differ.
	vec3 q = w_pos + vec3(rock_data.b * 97.0);
	float coarse = vnoise(q / coarse_m);
	float fine = vnoise(q / fine_m);
	float grain = (coarse * 0.6 + fine * 0.4) - 0.5;

	float wear = clamp(rock_data.r * wear_gain * (0.7 + 0.6 * fine), 0.0, 1.0);
	float crev = clamp(rock_data.g * crevice_gain, 0.0, 1.0);
	vec3 col = tint_base * (1.0 + grain * grain_strength * 2.0);
	col = mix(col, tint_worn, wear);
	col = mix(col, tint_crevice, crev);
	// Silt or lichen: a pale mottled patch that settles in the crevices.
	float silt = smoothstep(0.45, 0.75, coarse * 0.7 + fine * 0.3) * crev * silt_amount;
	col = mix(col, mix(tint_crevice, tint_worn, 0.5), silt);
	ALBEDO = col;
	ROUGHNESS = roughness;
	SPECULAR = 0.02;
	EMISSION += ALBEDO * world_ambient * absorb(depth_m);
}

void light() {
	vec3 path = LIGHT_IS_DIRECTIONAL ? absorb(depth_m) : vec3(1.0);
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * path * ATTENUATION * ndl / PI;
}
