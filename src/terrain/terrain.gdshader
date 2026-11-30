shader_type spatial;
// The sea floor: five palette-tinted layers (mud, sand, gravel, rock, cliff rock) blended per pixel (#1173, #1175).
// Weights come from the tile mesh's CUSTOM0 (four unorm bytes: mud, sand, gravel, rock; cliff rock is the rest, see
// TerrainLayerWeights). Each layer is a greyscale detail texture tinted by its swatch, plus a tangent-space normal texture.
// Flat ground projects the textures top-down on the tile's local x/z (the tile is in world metres, so the pattern stays
// on the ground). Steep ground would stretch that, so fragments whose surface normal's up component is below
// steep_threshold (blended over steep_blend) project from the side instead: the x-facing and z-facing planes, weighted by
// the normal (biplanar). Boundaries are broken by the macro-variation noise at two scales (macro_scale_m for the layer
// boundaries, macro_large_m for a slow brightness variation that hides the detail repeat); the blend is height-aware, so sand
// settles into the cracks of rock. Beyond detail_distance_m (fading over detail_fade_m) the detail and normal textures
// are skipped and the floor is its layer colours only.
// World light is as world_role.gdshader: directional light is absorbed by the depth of the fragment (water_light.gdshaderinc),
// as is the preset's ambient; spot and omni lights are not.
//
// Per-pixel cost: flat ground within the detail distance, 13 texture fetches (5 detail, up to 5 normal for the layers that
// have weight, 3 macro variation); triplanar only on steep fragments, where each detail and normal fetch becomes 3 (top plus
// the two side planes), so at worst 33. Beyond the detail distance: 3 fetches. No dependent reads, one normalize and
// about 70 ALU ops for the blend; the light() function is the same as world_role's. Vertex cost: two varyings.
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
// A second, larger macro noise (metres per repeat) and how strongly it brightens or darkens the floor (0 is off).
uniform float macro_large_m = 400.0;
uniform float macro_strength : hint_range(0.0, 1.0) = 0.3;
// Steep ground: below this surface-normal up component the side projections take over, blended across steep_blend.
uniform float steep_threshold : hint_range(0.0, 1.0) = 0.75;
uniform float steep_blend : hint_range(0.01, 0.5) = 0.12;
// Beyond this view distance (m) detail and normal textures are skipped; they fade out over detail_fade_m.
uniform float detail_distance_m = 60.0;
uniform float detail_fade_m = 25.0;
// How far the macro noise pushes a layer boundary, and how much a layer's own height decides the blend.
uniform float boundary_noise = 0.35;
uniform float height_blend = 0.45;
uniform float normal_strength = 1.0;
uniform float roughness : hint_range(0.0, 1.0) = 0.95;

varying vec4 w_mrsg;
varying float depth_m;
varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	depth_m = -(dot(world_depth_row.xyz, p) + world_depth_row.w);
	w_mrsg = CUSTOM0;
	local_pos = VERTEX;
	local_normal = NORMAL;
}

// A layer's greyscale detail at p (metres). Flat ground: one top-down fetch. Steep: the top fetch mixed with the x- and
// z-facing side planes (sw is their weights, summing to 1). Gradients come from the caller so the fetches may sit in branches.
float detail(sampler2D tex, vec3 p, vec3 dpx, vec3 dpy, float inv_m, float steep, vec2 sw) {
	vec2 s = vec2(inv_m);
	float top = textureGrad(tex, p.xz * s, dpx.xz * s, dpy.xz * s).r;
	if (steep <= 0.0) {
		return top;
	}
	float side = textureGrad(tex, p.zy * s, dpx.zy * s, dpy.zy * s).r * sw.x
		+ textureGrad(tex, p.xy * s, dpx.xy * s, dpy.xy * s).r * sw.y;
	return mix(top, side, steep);
}

// A layer's normal-map offset of the surface normal, in world axes.
vec3 tilt(sampler2D tex, vec3 p, vec3 dpx, vec3 dpy, float inv_m, float steep, vec2 sw) {
	vec2 s = vec2(inv_m);
	vec2 t = textureGrad(tex, p.xz * s, dpx.xz * s, dpy.xz * s).xy * 2.0 - 1.0;
	vec3 top = vec3(t.x, 0.0, t.y);
	if (steep <= 0.0) {
		return top;
	}
	// x-facing wall: map x runs along z, y along up. z-facing wall: map x along x, y along up.
	vec2 tx = textureGrad(tex, p.zy * s, dpx.zy * s, dpy.zy * s).xy * 2.0 - 1.0;
	vec2 tz = textureGrad(tex, p.xy * s, dpx.xy * s, dpy.xy * s).xy * 2.0 - 1.0;
	vec3 side = vec3(0.0, tx.y, tx.x) * sw.x + vec3(tz.x, tz.y, 0.0) * sw.y;
	return mix(top, side, steep);
}

void fragment() {
	float inv_m = 1.0 / detail_scale_m;
	vec3 dpx = dFdx(local_pos);
	vec3 dpy = dFdy(local_pos);
	vec3 ln = normalize(local_normal);
	float steep = 1.0 - smoothstep(steep_threshold - steep_blend, steep_threshold + steep_blend, ln.y);
	vec2 sw = abs(ln.xz);
	sw /= max(sw.x + sw.y, 0.0001);
	// 0 within the detail distance, 1 beyond it and its fade.
	float far = smoothstep(detail_distance_m, detail_distance_m + detail_fade_m, length(VERTEX));

	// CUSTOM0 = (mud, sand, gravel, rock); cliff rock is the remainder.
	vec4 wv = clamp(w_mrsg, 0.0, 1.0);
	float cliff = max(1.0 - wv.x - wv.y - wv.z - wv.w, 0.0);
	float w[5] = float[5](wv.x, wv.y, wv.z, wv.w, cliff);

	float d[5] = float[5](0.5, 0.5, 0.5, 0.5, 0.5);
	if (far < 1.0) {
		d[0] = mix(detail(detail_mud, local_pos, dpx, dpy, inv_m, steep, sw), 0.5, far);
		d[1] = mix(detail(detail_sand, local_pos, dpx, dpy, inv_m, steep, sw), 0.5, far);
		d[2] = mix(detail(detail_gravel, local_pos, dpx, dpy, inv_m, steep, sw), 0.5, far);
		d[3] = mix(detail(detail_rock, local_pos, dpx, dpy, inv_m, steep, sw), 0.5, far);
		d[4] = mix(detail(detail_cliff, local_pos, dpx, dpy, inv_m, steep, sw), 0.5, far);
	}
	vec3 noise = texture(macro_variation, local_pos.xz / macro_scale_m).rgb;
	vec2 noise2 = texture(macro_variation, local_pos.zx / (macro_scale_m * 0.37) + 0.5).rg;
	float jitter[5] = float[5](noise.r, noise.g, noise.b, noise2.r, noise2.g);
	// The large noise, on the plane that faces the surface: slow light and dark patches across the floor and cliffs.
	float big_top = texture(macro_variation, local_pos.xz / macro_large_m).b;
	float big_side = texture(macro_variation, vec2(local_pos.x + local_pos.z, local_pos.y) / macro_large_m).b;
	float big = mix(big_top, big_side, steep);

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
	ALBEDO = albedo * biome_tint * (1.0 + (big - 0.5) * 2.0 * macro_strength);
	ROUGHNESS = roughness;
	SPECULAR = 0.3;

	// The mesh normal in world axes, bent by the layers' normal maps. Skipped beyond the detail distance and for unused layers.
	vec3 n_world = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	if (far < 1.0) {
		vec3 t = vec3(0.0);
				if (b[0] > 0.0) { t += tilt(normal_mud, local_pos, dpx, dpy, inv_m, steep, sw) * b[0]; }
		if (b[1] > 0.0) { t += tilt(normal_sand, local_pos, dpx, dpy, inv_m, steep, sw) * b[1]; }
		if (b[2] > 0.0) { t += tilt(normal_gravel, local_pos, dpx, dpy, inv_m, steep, sw) * b[2]; }
		if (b[3] > 0.0) { t += tilt(normal_rock, local_pos, dpx, dpy, inv_m, steep, sw) * b[3]; }
		if (b[4] > 0.0) { t += tilt(normal_cliff, local_pos, dpx, dpy, inv_m, steep, sw) * b[4]; }
		t = t / total * normal_strength * (1.0 - far);
		n_world = normalize(n_world - t);
	}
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
