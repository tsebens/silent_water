shader_type spatial;
// The sea floor: five palette-tinted layers (mud, sand, gravel, rock, cliff rock) blended per pixel (#1173, #1175).
// Weights come from the tile mesh's CUSTOM0 (four unorm bytes: mud, sand, gravel, rock; cliff rock is the rest, see
// TerrainLayerWeights). Each layer is a greyscale detail texture tinted by its swatch, plus a tangent-space normal texture.
// Texture array (#2332): all five layers' maps are one sampler2DArray (layers), a slice per layer in TerrainLayerWeights
// order, each texel packing R detail, G roughness (0.5 where a layer has none), B and A the normal's x and y, so one fetch
// reads all of a layer. Only the three heaviest layers at a pixel are read and blended (layer_count, 2 or 3): the weight of
// the next heaviest is taken off all three, so a layer has faded to nothing by the time another overtakes it (no seam).
// Never quite all of it: an exact tie with the heaviest still leaves the tied layers a sliver each (#2370).
// Flat ground projects the textures top-down on the tile's local x/z (the tile is in world metres, so the pattern stays
// on the ground). Steep ground would stretch that, so fragments whose surface normal's up component is below
// steep_threshold (blended over steep_blend) project from the side instead: the x-facing and z-facing planes, weighted by
// the normal (biplanar). Boundaries are broken by the macro-variation noise at two scales (macro_scale_m for the layer
// boundaries, macro_large_m for a slow brightness variation that hides the detail repeat); the blend is height-aware, so sand
// settles into the cracks of rock. Two layers grade into each other over blend_width of score (#2345), and the height
// term is at full strength wherever a layer has half its weight or more, so at a boundary stones stand out of the sand and
// sand fills between them instead of a plain cross-fade. Beyond detail_distance_m (fading over detail_fade_m) the detail and normal textures
// are skipped and the floor is its layer colours only.
// World light is as world_role.gdshader: directional light is absorbed by the depth of the fragment (water_light.gdshaderinc),
// as is the preset's ambient; spot and omni lights are not.
// Biomes (#2333): a detail tile's vertex colour carries the biomes' blended look (BiomeGround): rgb multiplies the floor's
// colour (a palette swatch per biome, white when none), alpha scales sand's ripple normals. A mesh without vertex colours
// reads white, which is neutral. The biomes' layer bias is already in the CUSTOM0 weights.
//
// Stochastic tiling (#1701): the 4 m detail and normal textures would repeat in visible rows on large flats. Each fetch is
// instead the blend of two samples, each with its own hashed offset and rotation (Quilez's texture-repetition blend, with
// Heitz-Neyret contrast restoration so the blend does not grey out). Which two variants a fragment uses is a pure function
// of its position: the macro noise at that spot times tiling_variants picks a variant index, and its fraction says how far
// to the next (hash of the index gives offset and rotation). No time or random input, so it is deterministic. Normals are
// decoded, rotated back with their texture, and blended as vectors. Triplanar side planes get the same treatment. A uniform
// (stochastic_tiling) turns it off for a plain texture read.
//
// Second scale and mid-scale variation (#1702): the dominant layer (most weight at the pixel) is read again at
// detail_second_ratio times the first scale (4.3, not a whole number, so about 17 m), with a plain read (the first scale's
// stochastic blend already hides its repeat) and combined with the first, so the pattern does not repeat for hundreds of
// metres. A mid-scale (mid_scale_m, 10-30 m) brightness and roughness variation comes from one more macro_variation read:
// a darker silt drift or a lighter scoured strip. Subtle, and colour still comes only from the palette tints.
//
// Roughness per layer (#2331): each layer has its own roughness (rough_<layer>), blended with the same weights as the colour,
// so silt keeps a soft sheen under a lamp while gravel and rock stay matte. A soft layer (mud, sand, gravel) also has a
// roughness map (the array's green; 0.5 is neutral, so it only varies the layer's value). Mud is smoother on fresh
// mounds and in settled lows and rough in burrow openings; sand is coarser on ripple crests; gravel's stones are smoother
// than the silt between them. It comes in the same fetch as the detail. roughness_scale multiplies the result (1 is as authored).
//
// Sand's own tiling (#2330): sand's ripples have a heading, which a full-turn variant rotation would scramble patch by
// patch. Sand's fetches use a second Tiling with the same variants and offsets but a small turn (tiling_rotation_sand).
//
// Per-pixel cost (#2332): with tiling on, flat ground within the detail distance is 2 fetches for each of the (up to
// three) layers with weight, 1 for the second scale and 5 macro-variation reads (layer-boundary noise twice, the large
// noise on the top and side planes, the mid-scale drift): 8 texture fetches on a one-layer floor and at most 12 at a
// three-layer boundary (31 before the array); triplanar only on steep fragments, where each layer fetch becomes 3 (top
// plus the two side planes), the second scale 3 and the mid-scale 2, so at worst 27 (86 before). With tiling off: at most
// 9 flat. Beyond the detail distance: 5 fetches (the macro reads). Final fetch counts are those; the layer sort is about 10
// compares, the blend about 70 ALU ops, and the light() function is the same as world_role's. Vertex cost: two varyings.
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

// The layers' maps: a slice per layer (mud, sand, gravel, rock, cliff rock); R detail, G roughness, B/A the normal's xy.
uniform sampler2DArray layers : filter_linear_mipmap, repeat_enable;
// How many of the heaviest layers a pixel reads and blends (#2332): 3 keeps three-way boundaries, 2 is cheaper.
uniform int layer_count : hint_range(2, 3) = 3;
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
uniform float height_blend = 0.8;
// Score margin within which a layer still shows beside the top one (#2345). Two layers grade into each other while their
// weights differ by less than this: 0.25 cut a weight ramp to a quarter of its width and left hard blotches.
uniform float blend_width : hint_range(0.05, 1.0) = 0.5;
uniform float normal_strength = 1.0;
// Stochastic tiling of the detail and normal textures (#1701). Off is a plain texture read.
uniform bool stochastic_tiling = true;
// Variant indices the macro noise spans (more means finer patches), and how much of a full turn the variants rotate.
uniform float tiling_variants : hint_range(1.0, 32.0) = 8.0;
uniform float tiling_rotation : hint_range(0.0, 1.0) = 1.0;
// Sand is directional (current ripples): its variants turn only this much of a full turn, so the crests keep one heading.
uniform float tiling_rotation_sand : hint_range(0.0, 1.0) = 0.07;
// Second detail scale (#1702): ratio of its repeat to detail_scale_m (not a whole number), and how much it weighs.
uniform float detail_second_ratio : hint_range(1.5, 8.0) = 4.3;
uniform float detail_second_mix : hint_range(0.0, 1.0) = 0.5;
// Mid-scale brightness and roughness variation: metres per repeat (10-30), and strength (0 is off).
uniform float mid_scale_m : hint_range(10.0, 30.0) = 18.0;
uniform float mid_strength : hint_range(0.0, 1.0) = 0.12;
// Each layer's roughness, the strength of the soft layers' roughness maps, and a scale over the whole floor.
uniform float rough_mud : hint_range(0.0, 1.0) = 0.78;
uniform float rough_sand : hint_range(0.0, 1.0) = 0.88;
uniform float rough_gravel : hint_range(0.0, 1.0) = 0.84;
uniform float rough_rock : hint_range(0.0, 1.0) = 0.90;
uniform float rough_cliff : hint_range(0.0, 1.0) = 0.95;
uniform float rough_detail : hint_range(0.0, 2.0) = 1.0;
uniform float roughness_scale : hint_range(0.0, 2.0) = 1.0;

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

// One of the two variants a fragment blends: a UV transform (rotation and offset) hashed from the variant index.
struct Variant {
	mat2 rot;
	vec2 off;
};

struct Tiling {
	Variant a;
	Variant b;
	float w;
	bool on;
};

Variant make_variant(float index, float rotation) {
	vec2 h = fract(sin(vec2(127.1, 311.7) * index + vec2(index * 74.7, 269.5)) * 43758.5453);
	float ang = (h.x - 0.5) * 6.2831853 * rotation;
	float c = cos(ang);
	float sn = sin(ang);
	return Variant(mat2(vec2(c, sn), vec2(-sn, c)), h.y * vec2(1.0, 0.71) * 13.0);
}

// n is a macro-noise value in 0..1 at the fragment's position; rotation is the share of a full turn the variants span.
Tiling make_tiling(float n, float rotation) {
	float l = n * tiling_variants;
	float f = fract(l);
	f = min(f, 1.0 - f) * 2.0;
	Tiling t;
	t.a = make_variant(floor(l + 0.5), rotation);
	t.b = make_variant(floor(l), rotation);
	t.w = smoothstep(0.2, 0.8, f);
	t.on = stochastic_tiling;
	return t;
}

// Heitz-Neyret: a blend of two samples loses contrast around the mean; scale it back.
float restore(float w) {
	return 1.0 / sqrt(w * w + (1.0 - w) * (1.0 - w));
}

const int MAX_LAYERS = 3;

// A layer's maps at uv, tiled stochastically when on: x detail and y roughness (0..1, contrast restored), zw the normal's
// xy (-1..1, rotated back with its texture).
vec4 fetch_layer(float layer, vec2 uv, vec2 gx, vec2 gy, Tiling t) {
	if (!t.on) {
		vec4 c = textureGrad(layers, vec3(uv, layer), gx, gy);
		return vec4(c.xy, c.zw * 2.0 - 1.0);
	}
	vec4 ca = textureGrad(layers, vec3(t.a.rot * uv + t.a.off, layer), t.a.rot * gx, t.a.rot * gy);
	vec4 cb = textureGrad(layers, vec3(t.b.rot * uv + t.b.off, layer), t.b.rot * gx, t.b.rot * gy);
	float r = restore(t.w);
	vec2 grey = 0.5 + (mix(ca.xy, cb.xy, t.w) - 0.5) * r;
	// A rotation matrix's inverse is its transpose: v * m is transpose(m) * v.
	vec2 na = (ca.zw * 2.0 - 1.0) * t.a.rot;
	vec2 nb = (cb.zw * 2.0 - 1.0) * t.b.rot;
	return vec4(grey, mix(na, nb, t.w) * r);
}

// One layer at a fragment: its detail tone, its roughness map value and its normal-map offset of the surface normal (world axes).
struct Surface {
	float d;
	float r;
	vec3 t;
};

// A layer at p (metres). Flat ground: one top-down fetch. Steep: the top fetch mixed with the x- and z-facing side planes
// (sw is their weights, summing to 1). Gradients come from the caller so the fetches may sit in branches.
Surface sample_layer(int layer, vec3 p, vec3 dpx, vec3 dpy, float inv_m, float steep, vec2 sw, Tiling t) {
	vec2 s = vec2(inv_m);
	float l = float(layer);
	vec4 top = fetch_layer(l, p.xz * s, dpx.xz * s, dpy.xz * s, t);
	Surface o = Surface(top.x, top.y, vec3(top.z, 0.0, top.w));
	if (steep <= 0.0) {
		return o;
	}
	// x-facing wall: map x runs along z, y along up. z-facing wall: map x along x, y along up.
	vec4 fx = fetch_layer(l, p.zy * s, dpx.zy * s, dpy.zy * s, t);
	vec4 fz = fetch_layer(l, p.xy * s, dpx.xy * s, dpy.xy * s, t);
	o.d = mix(o.d, fx.x * sw.x + fz.x * sw.y, steep);
	o.r = mix(o.r, fx.y * sw.x + fz.y * sw.y, steep);
	o.t = mix(o.t, vec3(0.0, fx.w, fx.z) * sw.x + vec3(fz.z, fz.w, 0.0) * sw.y, steep);
	return o;
}

// A layer's detail again at a larger scale: plain reads, top plane plus the side planes when steep.
float detail_second(int layer, vec3 p, vec3 dpx, vec3 dpy, float inv_m, float steep, vec2 sw) {
	vec2 s = vec2(inv_m);
	float l = float(layer);
	float top = textureGrad(layers, vec3(p.xz * s, l), dpx.xz * s, dpy.xz * s).r;
	if (steep <= 0.0) {
		return top;
	}
	float side = textureGrad(layers, vec3(p.zy * s, l), dpx.zy * s, dpy.zy * s).r * sw.x
		+ textureGrad(layers, vec3(p.xy * s, l), dpx.xy * s, dpy.xy * s).r * sw.y;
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

	vec3 noise = texture(macro_variation, local_pos.xz / macro_scale_m).rgb;
	vec2 noise2 = texture(macro_variation, local_pos.zx / (macro_scale_m * 0.37) + 0.5).rg;
	Tiling tiling = make_tiling(noise2.g, tiling_rotation);
	Tiling tiling_sand = make_tiling(noise2.g, tiling_rotation_sand);
	float jitter[5] = float[5](noise.r, noise.g, noise.b, noise2.r, noise2.g);
	vec3 tints[5] = vec3[5](tint_mud, tint_sand, tint_gravel, tint_rock, tint_cliff);
	float rough_of[5] = float[5](rough_mud, rough_sand, rough_gravel, rough_rock, rough_cliff);

	// The layers by weight, heaviest first (an insertion sort of five). The kept layers lose the weight of the first one
	// left out, so a layer fades to nothing before it is dropped.
	int ord[5] = int[5](0, 1, 2, 3, 4);
	for (int i = 1; i < 5; i++) {
		for (int j = i; j > 0; j--) {
			if (w[ord[j]] > w[ord[j - 1]]) {
				int s = ord[j];
				ord[j] = ord[j - 1];
				ord[j - 1] = s;
			}
		}
	}
	int kept = clamp(layer_count, 1, MAX_LAYERS);
	// Kept just below the heaviest weight (#2370): where the first layer left out ties the kept ones (four layers at
	// 64/255), taking all of its weight off would leave none and the pixel black. The tied layers keep a sliver each instead.
	float cut = min(w[ord[kept]], w[ord[0]] - 0.0001);
	float lw[MAX_LAYERS];
	Surface sf[MAX_LAYERS];
	for (int k = 0; k < MAX_LAYERS; k++) {
		int l = ord[k];
		lw[k] = k < kept ? max(w[l] - cut, 0.0) : 0.0;
		sf[k] = Surface(0.5, 0.5, vec3(0.0));
		if (far < 1.0 && lw[k] > 0.0) {
			sf[k] = sample_layer(l, local_pos, dpx, dpy, inv_m, steep, sw, l == 1 ? tiling_sand : tiling);
			sf[k].d = mix(sf[k].d, 0.5, far);
		}
	}
	if (far < 1.0) {
		// Second scale on the dominant layer only: average with the first, restoring the contrast the average loses.
		float d2 = mix(detail_second(ord[0], local_pos, dpx, dpy, inv_m / detail_second_ratio, steep, sw), 0.5, far);
		float combined = 0.5 + (sf[0].d + d2 - 1.0) * 0.70710678;
		sf[0].d = mix(sf[0].d, clamp(combined, 0.0, 1.0), detail_second_mix);
	}
	// The large noise, on the plane that faces the surface: slow light and dark patches across the floor and cliffs.
	float big_top = texture(macro_variation, local_pos.xz / macro_large_m).b;
	float big_side = texture(macro_variation, vec2(local_pos.x + local_pos.z, local_pos.y) / macro_large_m).b;
	float big = mix(big_top, big_side, steep);

	// Height-aware blend: a layer's score is its weight, nudged by the macro noise and by its own height texture,
	// so the high parts of a rock layer stand out of sand and sand pools in the low ones.
	float score[MAX_LAYERS];
	float top = 0.0;
	for (int k = 0; k < MAX_LAYERS; k++) {
		score[k] = lw[k] + (jitter[ord[k]] - 0.5) * boundary_noise * lw[k] + (sf[k].d - 0.5) * height_blend * min(lw[k] * 2.0, 1.0);
		top = max(top, score[k]);
	}
	float total = 0.0;
	float b[MAX_LAYERS];
	for (int k = 0; k < MAX_LAYERS; k++) {
		// A layer with no weight here takes no part, however close the others' scores.
		b[k] = lw[k] > 0.0 ? max(score[k] - (top - blend_width), 0.0) : 0.0;
		total += b[k];
	}
	total = max(total, 0.0001);

	vec3 albedo = vec3(0.0);
	for (int k = 0; k < MAX_LAYERS; k++) {
		albedo += tints[ord[k]] * (0.7 + 0.6 * sf[k].d) * (b[k] / total);
	}
	// Mid-scale drift: the macro noise's red channel at mid_scale_m, offset so it is not the layer-boundary noise.
	float mid = texture(macro_variation, local_pos.xz / mid_scale_m + 0.31).r;
	if (steep > 0.0) {
		mid = mix(mid, texture(macro_variation, vec2(local_pos.x + local_pos.z, local_pos.y) / mid_scale_m + 0.31).r, steep);
	}
	ALBEDO = albedo * biome_tint * COLOR.rgb * (1.0 + (big - 0.5) * 2.0 * macro_strength) * (1.0 + (mid - 0.5) * 2.0 * mid_strength);
	// Each layer's own roughness, blended like its colour. The soft layers' maps vary their value around the layer's.
	float rough = 0.0;
	for (int k = 0; k < MAX_LAYERS; k++) {
		rough += (rough_of[ord[k]] + (sf[k].r - 0.5) * rough_detail * (1.0 - far)) * b[k];
	}
	rough /= total;
	// Lighter scoured patches are a little smoother, darker silt a little rougher.
	ROUGHNESS = clamp(rough * roughness_scale - (mid - 0.5) * 2.0 * mid_strength * 0.5, 0.0, 1.0);
	SPECULAR = 0.3;

	// The mesh normal in world axes, bent by the layers' normal maps. Skipped beyond the detail distance and for unused layers.
	vec3 n_world = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	if (far < 1.0) {
		vec3 t = vec3(0.0);
		for (int k = 0; k < MAX_LAYERS; k++) {
			// The biomes' ripple strength (vertex alpha) flattens sand's ripples where they would not form.
			t += sf[k].t * b[k] * (ord[k] == 1 ? COLOR.a : 1.0);
		}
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
