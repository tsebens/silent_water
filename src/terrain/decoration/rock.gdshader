shader_type spatial;
// The rock surface (#1880, faceted look #2299): one of the three rock swatches as the base, lightened along worn edges
// and darkened in crevices, from the rock build's vertex data (COLOR.r edge wear, COLOR.g crevice depth, COLOR.b per-rock
// seed, COLOR.a crack cell size / 32 m; tools/rockgen). Faces carry a few large cracks: a 3D cell pattern of the rock's
// own (model) space, each crack a faint dark line with a lighter lip and a shallow bump, far weaker than the edge wear.
// Silt (#2299) settles on upward faces and banks up from the ground, by an amount the decorator sets per instance from
// the biome (INSTANCE_CUSTOM.r; .g is where the ground sits on the rock, model metres above its origin).
// No UVs and no texture reads. A world role like vent.gdshader: directional light is absorbed by depth, ambient comes
// from the preset. Never emits. All colours are uniforms set from palette swatches by RockMaterial.
render_mode ambient_light_disabled, specular_schlick_ggx;

#include "res://src/world/water_light.gdshaderinc"

global uniform vec3 world_ambient;

uniform vec3 tint_base : source_color;
uniform vec3 tint_worn : source_color;
uniform vec3 tint_crevice : source_color;
uniform vec3 tint_silt : source_color;
// Metres per cell of the coarse and the fine octave of the colour grain.
uniform float coarse_m = 3.2;
uniform float fine_m = 0.35;
uniform float wear_gain : hint_range(0.0, 2.0) = 1.0;
uniform float crevice_gain : hint_range(0.0, 2.0) = 1.0;
uniform float grain_strength : hint_range(0.0, 1.0) = 0.35;
// Cracks: how dark the line is, how light its lip, how far the bump tilts the normal.
uniform float crack_dark : hint_range(0.0, 1.0) = 0.4;
uniform float crack_lip : hint_range(0.0, 1.0) = 0.22;
uniform float crack_bump : hint_range(0.0, 1.0) = 0.3;
// Silt bank height as a fraction of the rock's crack cell (about its size).
uniform float silt_bank : hint_range(0.0, 1.0) = 0.25;
uniform float roughness : hint_range(0.0, 1.0) = 0.95;

const float CRACK_SCALE_M = 32.0;

varying float depth_m;
varying vec3 w_pos;
varying vec3 m_pos;
varying vec4 rock_data;
varying vec2 silt_data;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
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

// Distance from x to the nearest edge of its 3D Voronoi cell, in cell units.
float cell_edge(vec3 x) {
	vec3 n = floor(x);
	vec3 f = fract(x);
	vec3 mg = vec3(0.0);
	vec3 mr = vec3(0.0);
	float md = 8.0;
	for (int k = -1; k <= 1; k++) {
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec3 g = vec3(float(i), float(j), float(k));
				vec3 r = g + hash33(n + g) - f;
				float d = dot(r, r);
				if (d < md) {
					md = d;
					mr = r;
					mg = g;
				}
			}
		}
	}
	md = 8.0;
	for (int k = -1; k <= 1; k++) {
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec3 g = mg + vec3(float(i), float(j), float(k));
				vec3 r = g + hash33(n + g) - f;
				vec3 dr = r - mr;
				if (dot(dr, dr) > 0.00001) {
					md = min(md, dot(0.5 * (mr + r), normalize(dr)));
				}
			}
		}
	}
	return md;
}

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	depth_m = -(dot(world_depth_row.xyz, p) + world_depth_row.w);
	w_pos = p;
	m_pos = VERTEX;
	rock_data = COLOR;
	silt_data = INSTANCE_CUSTOM.rg;
}

void fragment() {
	// The per-rock seed shifts the noise so neighbouring rocks of one variant differ.
	vec3 seed = vec3(rock_data.b * 97.0);
	vec3 q = w_pos + seed;
	float coarse = vnoise(q / coarse_m);
	float fine = vnoise(q / fine_m);
	float grain = (coarse * 0.6 + fine * 0.4) - 0.5;

	// Cracks, in the rock's own space so they keep their size when the instance is scaled.
	float cell_m = rock_data.a * CRACK_SCALE_M;
	float crack = 0.0;
	float lip = 0.0;
	float height_m = 0.0;
	if (cell_m > 0.01) {
		vec3 mp = m_pos + seed;
		vec3 warp = vec3(vnoise(mp * 4.0 / cell_m), vnoise(mp * 4.0 / cell_m + 17.0), vnoise(mp * 4.0 / cell_m + 41.0));
		float d = cell_edge(mp / cell_m + warp * 0.15);
		crack = 1.0 - smoothstep(0.0, 0.02, d);
		lip = (1.0 - smoothstep(0.02, 0.09, d)) * (1.0 - crack);
		height_m = smoothstep(0.0, 0.1, d) * 0.02 * cell_m;
	}

	// Edge wear: a narrow band along the bevels, broken up by fine noise; the crack lips add a little.
	float wn = vnoise(q / 0.15);
	float wear = smoothstep(0.45, 0.62, rock_data.r * wear_gain + (wn - 0.5) * 0.8);
	wear = max(wear, lip * crack_lip);
	float crev = clamp(max(rock_data.g * crevice_gain, crack * crack_dark), 0.0, 1.0);
	vec3 col = tint_base * (1.0 + grain * grain_strength * 2.0);
	col = mix(col, tint_worn, wear);
	col = mix(col, tint_crevice, crev);

	// Silt: on upward faces, and banked against the rock from the ground up.
	float silt = silt_data.r;
	if (silt > 0.0) {
		vec3 up_n = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
		float up = up_n.y + (vnoise(q / 0.4) - 0.5) * 0.35;
		float bank_m = max(silt_bank * max(cell_m, 0.3), 0.05);
		float above = m_pos.y - silt_data.g + (vnoise(q / 1.2) - 0.5) * bank_m;
		float cover = max(smoothstep(0.35, 0.75, up) * 0.85, 1.0 - smoothstep(0.0, bank_m, above));
		col = mix(col, tint_silt, clamp(cover * silt, 0.0, 1.0));
		height_m *= 1.0 - clamp(cover * silt, 0.0, 1.0);
	}

	// The crack bump, as a surface gradient from the screen-space change of the height.
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dFdx(height_m) * r1 + dFdy(height_m) * r2);
	if (cell_m > 0.01 && abs(det) > 1e-12) {
		NORMAL = normalize(abs(det) * NORMAL - grad * crack_bump);
	}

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
