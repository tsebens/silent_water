shader_type spatial;
// The sea floor: five palette-tinted layers (mud, sand, gravel, rock, cliff rock) blended per pixel (#1173).
// Weights come from the tile mesh's CUSTOM0 (four unorm bytes: mud, sand, gravel, rock; cliff rock is the rest, see
// TerrainLayerWeights). Each layer is a greyscale detail texture tinted by its swatch, projected top-down on the tile's
// local x/z (the tile is in world metres, so the pattern stays on the ground), plus a tangent-space normal texture.
// Boundaries are broken by the macro-variation noise; the blend is height-aware, so sand settles into the cracks of rock.
// World light is as world_role.gdshader: directional light is absorbed by the depth of the fragment (water_light.gdshaderinc),
// as is the preset's ambient; spot and omni lights are not.
//
// Per-pixel cost: 11 texture fetches (5 detail, 5 normal, 1 macro variation), no dependent reads, one normalize and
// about 60 ALU ops for the blend; the light() function is the same as world_role's. Vertex cost: one varying vec4 + float.
render_mode ambient_light_disabled, specular_schlick_ggx;

#include "res://src/world/water_light.gdshaderinc"

global uniform vec3 world_ambient;

uniform vec3 tint_mud : source_color = vec3(0.2);
uniform vec3 tint_sand : source_color = vec3(0.8);
uniform vec3 tint_gravel : source_color = vec3(0.5);
uniform vec3 tint_rock : source_color = vec3(0.3);
uniform vec3 tint_cliff : source_color = vec3(0.2);
// Biome tint: multiplies the whole floor. Neutral (white) by default.
uniform vec3 biome_tint : source_color = vec3(1.0);

uniform sampler2D detail_mud : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D detail_sand : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D detail_gravel : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D detail_rock : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D detail_cliff : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D normal_mud : filter_linear_mipmap, repeat_enable, hint_normal;
uniform sampler2D normal_sand : filter_linear_mipmap, repeat_enable, hint_normal;
uniform sampler2D normal_gravel : filter_linear_mipmap, repeat_enable, hint_normal;
uniform sampler2D normal_rock : filter_linear_mipmap, repeat_enable, hint_normal;
uniform sampler2D normal_cliff : filter_linear_mipmap, repeat_enable, hint_normal;
uniform sampler2D macro_variation : filter_linear_mipmap, repeat_enable, hint_default_white;

// Metres one detail texture repeat covers, and the macro noise's repeat.
uniform float detail_scale_m = 4.0;
uniform float macro_scale_m = 60.0;
// How far the macro noise pushes a layer boundary, and how much a layer's own height decides the blend.
uniform float boundary_noise = 0.35;
uniform float height_blend = 0.45;
uniform float normal_strength = 1.0;
uniform float roughness : hint_range(0.0, 1.0) = 0.95;

varying vec4 w_mrsg;
varying float depth_m;
varying vec3 local_pos;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	depth_m = -(dot(world_depth_row.xyz, p) + world_depth_row.w);
	w_mrsg = CUSTOM0;
	local_pos = VERTEX;
}

// Tangent-space normal of a top-down layer as an offset of the up-facing normal (x, z of the ground).
vec2 tilt(sampler2D tex, vec2 uv) {
	vec3 n = texture(tex, uv).xyz * 2.0 - 1.0;
	return n.xy;
}

void fragment() {
	vec2 uv = local_pos.xz / detail_scale_m;
	// CUSTOM0 = (mud, sand, gravel, rock); cliff rock is the remainder.
	vec4 wv = clamp(w_mrsg, 0.0, 1.0);
	float cliff = max(1.0 - wv.x - wv.y - wv.z - wv.w, 0.0);
	float w[5] = float[5](wv.x, wv.y, wv.z, wv.w, cliff);

	float d[5] = float[5](texture(detail_mud, uv).r, texture(detail_sand, uv).r, texture(detail_gravel, uv).r,
		texture(detail_rock, uv).r, texture(detail_cliff, uv).r);
	vec3 noise = texture(macro_variation, local_pos.xz / macro_scale_m).rgb;
	vec2 noise2 = texture(macro_variation, local_pos.zx / (macro_scale_m * 0.37) + 0.5).rg;
	float jitter[5] = float[5](noise.r, noise.g, noise.b, noise2.r, noise2.g);

	// Height-aware blend: a layer's score is its weight, nudged by the macro noise and by its own height texture,
	// so the high parts of a rock layer stand out of sand and sand pools in the low ones.
	float score[5];
	float top = 0.0;
	for (int i = 0; i < 5; i++) {
		score[i] = w[i] + (jitter[i] - 0.5) * boundary_noise * w[i] + (d[i] - 0.5) * height_blend * w[i];
		top = max(top, score[i]);
	}
	float total = 0.0;
	float b[5];
	for (int i = 0; i < 5; i++) {
		b[i] = max(score[i] - (top - 0.25), 0.0);
		total += b[i];
	}
	total = max(total, 0.0001);

	vec3 tints[5] = vec3[5](tint_mud, tint_sand, tint_gravel, tint_rock, tint_cliff);
	vec3 albedo = vec3(0.0);
	for (int i = 0; i < 5; i++) {
		albedo += tints[i] * (0.7 + 0.6 * d[i]) * (b[i] / total);
	}
	ALBEDO = albedo * biome_tint;
	ROUGHNESS = roughness;
	SPECULAR = 0.3;

	vec2 t = (tilt(normal_mud, uv) * b[0] + tilt(normal_sand, uv) * b[1] + tilt(normal_gravel, uv) * b[2]
		+ tilt(normal_rock, uv) * b[3] + tilt(normal_cliff, uv) * b[4]) / total * normal_strength;
	// The mesh normal in world axes, bent by the layers' normal maps (top-down: the map's x is world x, y is world z).
	vec3 n_world = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	n_world = normalize(vec3(n_world.x - t.x, n_world.y, n_world.z - t.y));
	NORMAL = normalize(mat3(VIEW_MATRIX) * n_world);

	EMISSION += ALBEDO * world_ambient * absorb(depth_m);
}

void light() {
	vec3 path = LIGHT_IS_DIRECTIONAL ? absorb(depth_m) : vec3(1.0);
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * path * ATTENUATION * ndl / PI;
	vec3 h = normalize(LIGHT + VIEW);
	float shininess = pow(2.0, (1.0 - ROUGHNESS) * 9.0 + 1.0);
	SPECULAR_LIGHT += LIGHT_COLOR * path * ATTENUATION * SPECULAR_AMOUNT * ndl
		* pow(max(dot(NORMAL, h), 0.0), shininess) * (shininess + 8.0) / (8.0 * PI);
}
