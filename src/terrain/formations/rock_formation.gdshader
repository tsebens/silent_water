shader_type spatial;
// The rock formations' surface (M36.4, #2412): the decoration rocks' look (`rock.gdshader`) driven by the surface data the
// carve writes into the mesh (RockMesh) in place of baked maps:
// - UV: the bedding frame (u along the guide, y up), metres: a faint banding along the beds that follows them round bends;
// - UV2: on bevels, (along the edge in metres, across it 0..1): edge wear broken up along the edge;
// - COLOR: r edge wear, g crevice, b the block's seed, a crack cell size / 32 m;
// - CUSTOM0: x occlusion, y recess (m), z height over the seabed (m), w set-back from the wall's line (m).
// The default values below are placeholders: tuning them is a look pass (Tristan). debug_view shows one channel of the data.
// A world role like rock.gdshader: directional light is absorbed by depth, ambient comes from the preset; never emits. All
// colours are uniforms set from palette swatches by RockFormationMaterial.
render_mode ambient_light_disabled, specular_schlick_ggx;

#include "res://src/world/water_light.gdshaderinc"

global uniform vec3 world_ambient;

uniform vec3 tint_base : source_color;
uniform vec3 tint_worn : source_color;
uniform vec3 tint_crevice : source_color;
uniform vec3 tint_silt : source_color;
// Colour grain: metres per cell of the coarse and the fine octave.
uniform float coarse_m = 3.2;
uniform float fine_m = 0.35;
uniform float grain_strength : hint_range(0.0, 1.0) = 0.3;
// Bedding: how thick a bed is, how far along it wanders, how strongly it shows.
uniform float bed_m = 0.9;
uniform float bed_wander_m = 14.0;
uniform float bed_strength : hint_range(0.0, 1.0) = 0.12;
uniform float wear_gain : hint_range(0.0, 2.0) = 1.0;
// How far along an edge the wear breaks up.
uniform float wear_break_m = 0.5;
uniform float crevice_gain : hint_range(0.0, 2.0) = 0.8;
// How much the occlusion takes from the ambient and the direct light.
uniform float occlusion_ambient : hint_range(0.0, 1.0) = 0.8;
uniform float occlusion_direct : hint_range(0.0, 1.0) = 0.35;
// Silt on upward faces, and banked against the rock from the seabed up (metres).
uniform float silt_amount : hint_range(0.0, 1.0) = 0.6;
uniform float silt_bank_m = 1.2;
uniform float roughness : hint_range(0.0, 1.0) = 0.95;
// 0 the surface; 1 wear, 2 crevice, 3 occlusion, 4 bedding UV, 5 bevel UV, 6 height over the seabed (grey ramps and UVs
// as red-green, for checking the data).
uniform int debug_view : hint_range(0, 6) = 0;

varying float depth_m;
varying vec3 w_pos;
varying vec4 data;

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
	data = CUSTOM0;
}

void fragment() {
	vec3 seed = vec3(COLOR.b * 97.0);
	vec3 q = w_pos + seed;
	float grain = (vnoise(q / coarse_m) * 0.6 + vnoise(q / fine_m) * 0.4) - 0.5;

	// Beds: bands up the frame, their edges wandering along it.
	float wander = (vnoise(vec3(UV.x / bed_wander_m, UV.y / (bed_m * 6.0), COLOR.b * 7.0)) - 0.5) * bed_m * 1.5;
	float bed = vnoise(vec3(UV.x / (bed_wander_m * 2.0), (UV.y + wander) / bed_m, 3.0)) - 0.5;

	// Wear: the bevel band, broken along the edge, strongest across its middle.
	float across = 1.0 - abs(UV2.y * 2.0 - 1.0);
	float along_n = vnoise(vec3(UV2.x / wear_break_m, COLOR.b * 13.0, 0.0));
	float wear = smoothstep(0.45, 0.62, COLOR.r * wear_gain * (0.75 + 0.25 * across) + (along_n - 0.5) * 0.6);
	float crev = clamp(COLOR.g * crevice_gain, 0.0, 1.0);

	vec3 col = tint_base * (1.0 + grain * grain_strength * 2.0 + bed * bed_strength * 2.0);
	col = mix(col, tint_worn, wear);
	col = mix(col, tint_crevice, crev);

	// Silt: on upward faces, and banked from the seabed up.
	vec3 up_n = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float up = up_n.y + (vnoise(q / 0.4) - 0.5) * 0.35;
	float above = data.z + (vnoise(q / 1.2) - 0.5) * silt_bank_m;
	float cover = max(smoothstep(0.35, 0.75, up) * 0.85, 1.0 - smoothstep(0.0, silt_bank_m, above));
	col = mix(col, tint_silt, clamp(cover * silt_amount, 0.0, 1.0));

	if (debug_view == 1) {
		col = vec3(COLOR.r);
	} else if (debug_view == 2) {
		col = vec3(COLOR.g);
	} else if (debug_view == 3) {
		col = vec3(1.0 - data.x);
	} else if (debug_view == 4) {
		col = vec3(fract(UV.x / 4.0), fract(UV.y / 4.0), 0.0);
	} else if (debug_view == 5) {
		col = vec3(fract(UV2.x / 2.0), UV2.y, 0.0);
	} else if (debug_view == 6) {
		col = vec3(clamp(data.z / 20.0, 0.0, 1.0));
	}

	ALBEDO = col;
	ROUGHNESS = roughness;
	SPECULAR = 0.02;
	float amb = debug_view == 0 ? 1.0 - data.x * occlusion_ambient : 1.0;
	EMISSION += ALBEDO * world_ambient * absorb(depth_m) * amb;
}

void light() {
	vec3 path = LIGHT_IS_DIRECTIONAL ? absorb(depth_m) : vec3(1.0);
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	float shade = debug_view == 0 ? 1.0 - data.x * occlusion_direct : 1.0;
	DIFFUSE_LIGHT += LIGHT_COLOR * path * ATTENUATION * ndl * shade / PI;
}
