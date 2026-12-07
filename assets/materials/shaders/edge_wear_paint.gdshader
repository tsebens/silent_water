shader_type spatial;
// Painted metal that wears to polished metal on exposed edges (#2262). For meshes built by tools/template_fit, which
// bake two mask maps and a normal map per part (godot_export.py):
//   wear_map:  R ambient occlusion (1 open, 0 enclosed), G convex-edge mask (0 open faces and creases, 1 outside edges).
//   paint_map: R trim paint (0 body colour, 1 trim colour), G dark coating (1 where the surface is the dark finish).
//   baked_normal: tangent-space normal carried over from the source mesh.
// Three pre-made surfaces (assets/materials/library) supply the grain: paint, dark, worn. Their base colour maps are
// used as brightness only (divided by *_albedo_mean) and tinted by the colours here, so the colours stay knobs.
// The surfaces are laid on in model space, two planes per fragment (biplanar), so every part has the same grain size
// whatever its UV layout: 9 maps x 2 planes + 3 part maps = 21 samples.
// Wear: paint is worn through where the edge mask, held back by occlusion, passes a threshold. Noise at three sizes
// moves the threshold between edge_lo and edge_hi: broad patches decide where an edge is heavily worn and where it
// is barely touched, chips widen and narrow the band, and a fine grain makes its boundary ragged. edge_hi may go
// above 1, the mask's value on the very crest, so that in places the paint survives right over the edge and the
// worn line breaks. The boundary itself is crisp (paint is either there or not). exposed_wear adds scuffs on open,
// exposed faces away from edges (off by default). Worn metal is the worn surface: metallic and smooth.
render_mode specular_schlick_ggx;

group_uniforms part_maps;
uniform sampler2D baked_normal : hint_normal, filter_linear_mipmap;
uniform sampler2D wear_map : hint_default_white, filter_linear_mipmap;
uniform sampler2D paint_map : hint_default_black, filter_linear_mipmap;
uniform float baked_normal_strength : hint_range(0.0, 2.0) = 1.0;

group_uniforms paint;
uniform vec4 paint_color : source_color = vec4(0.42, 0.44, 0.46, 1.0);
uniform vec4 trim_color : source_color = vec4(0.80, 0.45, 0.10, 1.0);
uniform sampler2D paint_albedo : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D paint_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D paint_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform float paint_albedo_mean : hint_range(0.05, 1.0) = 0.5;
uniform float paint_roughness_scale : hint_range(0.0, 2.0) = 1.0;

group_uniforms dark;
uniform vec4 dark_color : source_color = vec4(0.10, 0.11, 0.12, 1.0);
uniform sampler2D dark_albedo : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D dark_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D dark_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform float dark_albedo_mean : hint_range(0.05, 1.0) = 0.2;
uniform float dark_roughness_scale : hint_range(0.0, 2.0) = 1.0;

group_uniforms worn;
uniform vec4 worn_color : source_color = vec4(0.78, 0.78, 0.76, 1.0);
uniform sampler2D worn_albedo : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D worn_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D worn_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform float worn_albedo_mean : hint_range(0.05, 1.0) = 0.8;
uniform float worn_roughness_scale : hint_range(0.0, 2.0) = 1.0;
uniform float worn_metallic : hint_range(0.0, 1.0) = 1.0;

group_uniforms surface;
uniform float metres_per_repeat = 1.0;                         // size of one repeat of the surface textures
uniform float detail_normal_strength : hint_range(0.0, 2.0) = 1.0;

group_uniforms wear;
uniform float edge_lo : hint_range(0.0, 1.0) = 0.02;           // edge-mask value the widest wear reaches out to
uniform float edge_hi : hint_range(0.0, 1.5) = 1.15;           // threshold where wear is least; above 1 the line breaks
uniform float edge_softness : hint_range(0.001, 0.3) = 0.02;   // width of the paint's boundary, in mask units
uniform float wear_amount : hint_range(0.0, 1.0) = 0.5;        // overall: 0 barely worn, 1 heavily worn
uniform float ao_lo : hint_range(0.0, 1.0) = 0.70;             // occlusion below this is enclosed: no wear
uniform float ao_hi : hint_range(0.0, 1.0) = 0.97;             // occlusion above this is fully exposed
uniform float ao_protects : hint_range(0.0, 1.0) = 1.0;        // how firmly enclosed places are kept from wearing
uniform float exposed_wear : hint_range(0.0, 1.0) = 0.0;       // scuffs on open, exposed faces away from any edge
uniform float patch_scale = 2.5;                               // broad patches: noise cells per metre
uniform float chip_scale = 18.0;                               // chips
uniform float grain_scale = 110.0;                             // ragged boundary
uniform float patch_strength : hint_range(0.0, 1.0) = 0.55;    // share of the variation each size carries
uniform float chip_strength : hint_range(0.0, 1.0) = 0.35;
uniform float grain_strength : hint_range(0.0, 1.0) = 0.10;
uniform float ao_darken : hint_range(0.0, 1.0) = 0.3;          // how much occlusion darkens the paint
uniform bool show_mask = false;                                // debug: draw the wear amount in grey

varying vec3 model_pos;
varying vec3 model_nrm;

void vertex() {
	model_pos = VERTEX;
	model_nrm = NORMAL;
}

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

// Value noise in three dimensions, two octaves, 0..1.
float value_noise(vec3 p) {
	float total = 0.0;
	float amp = 0.65;
	for (int i = 0; i < 2; i++) {
		vec3 c = floor(p);
		vec3 f = fract(p);
		f = f * f * (3.0 - 2.0 * f);
		float x00 = mix(hash31(c), hash31(c + vec3(1.0, 0.0, 0.0)), f.x);
		float x10 = mix(hash31(c + vec3(0.0, 1.0, 0.0)), hash31(c + vec3(1.0, 1.0, 0.0)), f.x);
		float x01 = mix(hash31(c + vec3(0.0, 0.0, 1.0)), hash31(c + vec3(1.0, 0.0, 1.0)), f.x);
		float x11 = mix(hash31(c + vec3(0.0, 1.0, 1.0)), hash31(c + vec3(1.0, 1.0, 1.0)), f.x);
		total += mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z) * amp;
		p *= 2.13;
		amp *= 0.35;
	}
	return total / 0.8775;
}

// The two planes that face the surface most squarely, and their weights (after Inigo Quilez's biplanar mapping).
void biplanar_axes(vec3 n, out ivec3 major, out ivec3 median, out vec2 weight) {
	n = abs(n);
	major = (n.x > n.y && n.x > n.z) ? ivec3(0, 1, 2) : (n.y > n.z) ? ivec3(1, 2, 0) : ivec3(2, 0, 1);
	ivec3 minor = (n.x < n.y && n.x < n.z) ? ivec3(0, 1, 2) : (n.y < n.z) ? ivec3(1, 2, 0) : ivec3(2, 0, 1);
	median = ivec3(3) - minor - major;
	weight = clamp((vec2(n[major.x], n[median.x]) - 0.5773) / (1.0 - 0.5773), 0.0, 1.0);
	weight = weight * weight;
	weight /= max(weight.x + weight.y, 1e-4);
}

void fragment() {
	vec3 p = model_pos / metres_per_repeat;
	vec3 dpdx = dFdx(p);
	vec3 dpdy = dFdy(p);
	ivec3 ma;
	ivec3 me;
	vec2 w;
	biplanar_axes(normalize(model_nrm), ma, me, w);
	vec2 uv_a = vec2(p[ma.y], p[ma.z]);
	vec2 uv_b = vec2(p[me.y], p[me.z]);
	vec2 dax = vec2(dpdx[ma.y], dpdx[ma.z]);
	vec2 day = vec2(dpdy[ma.y], dpdy[ma.z]);
	vec2 dbx = vec2(dpdx[me.y], dpdx[me.z]);
	vec2 dby = vec2(dpdy[me.y], dpdy[me.z]);

	vec3 part_wear = texture(wear_map, UV).rgb;
	vec3 part_paint = texture(paint_map, UV).rgb;
	float ao = part_wear.r;
	float edge = part_wear.g;
	float trim = part_paint.r;
	float dark = part_paint.g;

	// Wear amount. Each noise is stretched to use its whole range (value noise bunches round the middle).
	float patches = smoothstep(0.25, 0.75, value_noise(model_pos * patch_scale + vec3(17.0)));
	float chips = smoothstep(0.2, 0.8, value_noise(model_pos * chip_scale));
	float ragged = value_noise(model_pos * grain_scale);
	float variation = (patches * patch_strength + chips * chip_strength + ragged * grain_strength) / max(patch_strength + chip_strength + grain_strength, 1e-3);
	float exposure = smoothstep(ao_lo, ao_hi, ao);
	float signal = edge * mix(1.0, exposure, ao_protects);
	float threshold = mix(edge_lo, edge_hi, clamp(variation + (0.5 - wear_amount), 0.0, 1.0));
	float wear = smoothstep(threshold - edge_softness, threshold + edge_softness, signal);
	wear = max(wear, exposure * smoothstep(1.0 - exposed_wear * 0.5, 1.0 - exposed_wear * 0.5 + 0.03, value_noise(model_pos * chip_scale * 3.1)));
	wear = clamp(wear, 0.0, 1.0);

	// The three surfaces, two planes each.
	float paint_l = dot(textureGrad(paint_albedo, uv_a, dax, day).rgb * w.x + textureGrad(paint_albedo, uv_b, dbx, dby).rgb * w.y, vec3(0.2126, 0.7152, 0.0722));
	float dark_l = dot(textureGrad(dark_albedo, uv_a, dax, day).rgb * w.x + textureGrad(dark_albedo, uv_b, dbx, dby).rgb * w.y, vec3(0.2126, 0.7152, 0.0722));
	float worn_l = dot(textureGrad(worn_albedo, uv_a, dax, day).rgb * w.x + textureGrad(worn_albedo, uv_b, dbx, dby).rgb * w.y, vec3(0.2126, 0.7152, 0.0722));
	float paint_r = textureGrad(paint_roughness, uv_a, dax, day).r * w.x + textureGrad(paint_roughness, uv_b, dbx, dby).r * w.y;
	float dark_r = textureGrad(dark_roughness, uv_a, dax, day).r * w.x + textureGrad(dark_roughness, uv_b, dbx, dby).r * w.y;
	float worn_r = textureGrad(worn_roughness, uv_a, dax, day).r * w.x + textureGrad(worn_roughness, uv_b, dbx, dby).r * w.y;
	vec2 paint_na = textureGrad(paint_normal, uv_a, dax, day).xy * 2.0 - 1.0;
	vec2 paint_nb = textureGrad(paint_normal, uv_b, dbx, dby).xy * 2.0 - 1.0;
	vec2 dark_na = textureGrad(dark_normal, uv_a, dax, day).xy * 2.0 - 1.0;
	vec2 dark_nb = textureGrad(dark_normal, uv_b, dbx, dby).xy * 2.0 - 1.0;
	vec2 worn_na = textureGrad(worn_normal, uv_a, dax, day).xy * 2.0 - 1.0;
	vec2 worn_nb = textureGrad(worn_normal, uv_b, dbx, dby).xy * 2.0 - 1.0;

	vec3 base_albedo = mix(mix(paint_color.rgb, trim_color.rgb, trim) * (paint_l / paint_albedo_mean), dark_color.rgb * (dark_l / dark_albedo_mean), dark);
	base_albedo *= mix(1.0, ao, ao_darken);
	float base_rough = mix(paint_r * paint_roughness_scale, dark_r * dark_roughness_scale, dark);
	vec3 worn_albedo_c = worn_color.rgb * (worn_l / worn_albedo_mean);

	ALBEDO = show_mask ? vec3(wear) : mix(base_albedo, worn_albedo_c, wear);
	ROUGHNESS = clamp(mix(base_rough, worn_r * worn_roughness_scale, wear), 0.03, 1.0);
	METALLIC = show_mask ? 0.0 : mix(0.0, worn_metallic, wear);
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;

	// Normal: the baked map in tangent space, then the surface grain, which lives in model space.
	vec3 bn = texture(baked_normal, UV).xyz * 2.0 - 1.0;
	bn.xy *= baked_normal_strength;
	vec3 n = normalize(TANGENT * bn.x + BINORMAL * bn.y + NORMAL * bn.z);
	vec2 grain_a = mix(mix(paint_na, dark_na, dark), worn_na, wear) * w.x;
	vec2 grain_b = mix(mix(paint_nb, dark_nb, dark), worn_nb, wear) * w.y;
	vec3 grain = vec3(0.0);
	grain[ma.y] += grain_a.x;
	grain[ma.z] += grain_a.y;
	grain[me.y] += grain_b.x;
	grain[me.z] += grain_b.y;
	NORMAL = normalize(n + mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * grain) * detail_normal_strength);
}
