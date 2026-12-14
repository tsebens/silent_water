shader_type spatial;
// Weathered steel for seabed structures (#2422): heavy paint over plate, rusting. Built like the concrete shader
// (assets/materials/shaders/concrete_wear.gdshader) so steel and concrete on one structure share a scale and one silt.
// Three surfaces:
//   paint  the coat: a colour over a fine detail set
//   rust   where the coat has failed: in patches on the faces, in runs below them on walls, along edges and in
//          creases. A thin rim of primer shows where the coat is lifting round each patch.
//   silt   silt and biofilm: on up-facing surfaces, in crevices, a thin film everywhere
// Masks come from a structure's baked maps, sampled at UV: edge_map (1 on convex edges), ao_map (1 open, 0 enclosed),
// baked_normal. Every surface set is sampled triplanar in OBJECT space, in metres, so a look reads the same on a 3 m
// pod and a 25 m gantry (wear_blend.gdshader tiles per UV unit, which suits hand-sized parts only).
// Tune everything in the Inspector; nothing is final.
render_mode specular_schlick_ggx;

group_uniforms baked;
uniform sampler2D baked_normal : hint_normal, filter_linear_mipmap;
uniform sampler2D ao_map : hint_default_white, filter_linear_mipmap;
uniform sampler2D edge_map : hint_default_black, filter_linear_mipmap;
uniform float baked_normal_strength : hint_range(0.0, 2.0) = 1.0;

group_uniforms paint;
uniform vec4 paint_color : source_color = vec4(0.435, 0.435, 0.47, 1.0);
uniform sampler2D paint_detail : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paint_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paint_roughness_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float paint_roughness : hint_range(0.0, 1.0) = 0.8;     // scales the roughness map
uniform float paint_tile_m = 0.4;                               // metres per repeat of the paint's detail
uniform float paint_normal_strength : hint_range(0.0, 2.0) = 0.6;
uniform vec4 primer_color : source_color = vec4(0.78, 0.64, 0.49, 1.0);
uniform float primer_rim : hint_range(0.0, 1.0) = 0.6;          // how strongly primer shows round the rust

group_uniforms rust;
uniform vec4 rust_color : source_color = vec4(0.4, 0.2, 0.12, 1.0);
uniform sampler2D rust_detail : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_roughness_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rust_roughness : hint_range(0.0, 1.0) = 0.95;
uniform float rust_metallic : hint_range(0.0, 1.0) = 0.15;
uniform float rust_tile_m = 0.8;
uniform float rust_normal_strength : hint_range(0.0, 2.0) = 1.2;
uniform float rust_cover : hint_range(0.0, 1.0) = 0.22;         // share of the faces that have rusted through
uniform float rust_patch_m = 1.6;                               // size of the rust patches, metres
uniform float rust_fine_m = 0.12;                               // size of the ragged detail on a patch's boundary
uniform float rust_ragged : hint_range(0.0, 1.0) = 0.55;
uniform float rust_edges : hint_range(0.0, 1.0) = 0.8;          // rust along convex edges
uniform float edge_lo : hint_range(0.0, 1.0) = 0.05;            // edge-map value where edge rust starts
uniform float edge_hi : hint_range(0.0, 1.0) = 0.35;
uniform float rust_crevice : hint_range(0.0, 1.0) = 0.7;        // rust where the AO is low: seams, under flanges
uniform float crevice_ao_lo : hint_range(0.0, 1.0) = 0.35;
uniform float crevice_ao_hi : hint_range(0.0, 1.0) = 0.8;
uniform float rust_runs : hint_range(0.0, 1.0) = 0.6;           // stains running down walls below the patches
uniform float run_length_m = 1.8;
uniform float run_width_m = 0.12;

group_uniforms silt;
uniform vec4 silt_tint : source_color = vec4(1.0);
uniform sampler2D silt_albedo : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D silt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D silt_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float silt_tile_m = 2.0;
uniform float silt_top : hint_range(0.0, 1.0) = 0.8;            // on faces that look up
uniform float silt_crevice : hint_range(0.0, 1.0) = 0.35;       // where the AO is low
uniform float silt_film : hint_range(0.0, 1.0) = 0.1;           // a thin film everywhere
uniform float silt_up_lo : hint_range(-1.0, 1.0) = 0.35;        // normal.y where silt starts to settle
uniform float silt_up_hi : hint_range(-1.0, 1.0) = 0.85;
uniform float silt_breakup_m = 3.0;
uniform float silt_normal_strength : hint_range(0.0, 2.0) = 0.6;

group_uniforms shading;
uniform float triplanar_sharpness : hint_range(1.0, 16.0) = 6.0;
uniform float ao_darken : hint_range(0.0, 1.0) = 0.5;
uniform float macro_m = 7.0;                                    // large, faint variation in the paint, metres
uniform float macro_strength : hint_range(0.0, 0.5) = 0.1;
uniform int debug_view : hint_range(0, 4) = 0;                  // 1 edge, 2 ao, 3 rust, 4 silt

varying vec3 obj_pos;
varying vec3 obj_nrm;

void vertex() {
	obj_pos = VERTEX;
	obj_nrm = NORMAL;
}

// ---- noise (object space, 3D value noise), as in concrete_wear.gdshader
float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 c = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash31(c), hash31(c + vec3(1, 0, 0)), f.x), mix(hash31(c + vec3(0, 1, 0)), hash31(c + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash31(c + vec3(0, 0, 1)), hash31(c + vec3(1, 0, 1)), f.x), mix(hash31(c + vec3(0, 1, 1)), hash31(c + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

float fbm(vec3 p) {
	return vnoise(p) * 0.57 + vnoise(p * 2.07 + 11.3) * 0.29 + vnoise(p * 4.13 + 37.1) * 0.14;
}

// ---- triplanar sampling: X plane (z, y), Y plane (x, z), Z plane (x, y)
struct Tri { vec2 ux; vec2 uy; vec2 uz; vec3 w; };

Tri tri_setup(vec3 p, vec3 n, float tile) {
	Tri t;
	vec3 q = p / tile;
	t.ux = vec2(q.z, -q.y);
	t.uy = vec2(q.x, -q.z);
	t.uz = vec2(q.x, -q.y);
	vec3 w = pow(abs(n), vec3(triplanar_sharpness));
	t.w = w / (w.x + w.y + w.z);
	return t;
}

vec4 tri4(sampler2D s, Tri t) {
	return texture(s, t.ux) * t.w.x + texture(s, t.uy) * t.w.y + texture(s, t.uz) * t.w.z;
}

// Triplanar normal by whiteout blending onto the object-space normal `n` (after Ben Golus), returned in object space.
vec3 tri_normal(sampler2D s, Tri t, vec3 n, float strength) {
	vec3 tx = texture(s, t.ux).xyz * 2.0 - 1.0;
	vec3 ty = texture(s, t.uy).xyz * 2.0 - 1.0;
	vec3 tz = texture(s, t.uz).xyz * 2.0 - 1.0;
	tx.xy *= strength; ty.xy *= strength; tz.xy *= strength;
	tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
	ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
	tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
	return normalize(tx.zyx * t.w.x + ty.xzy * t.w.y + tz.xyz * t.w.z);
}

// The rust field before thresholding: broad patches with a ragged boundary.
float rust_field(vec3 p) {
	return fbm(p / rust_patch_m + 7.3) + (vnoise(p / rust_fine_m + 2.9) - 0.5) * 0.3 * rust_ragged;
}

void fragment() {
	// Baked shape normal, tangent space -> view -> object.
	vec3 nb = texture(baked_normal, UV).xyz * 2.0 - 1.0;
	nb.xy *= baked_normal_strength;
	vec3 nb_view = normalize(TANGENT * nb.x + BINORMAL * nb.y + NORMAL * nb.z);
	vec3 n_obj = normalize((inverse(MODEL_MATRIX) * INV_VIEW_MATRIX * vec4(nb_view, 0.0)).xyz);
	// The face's own normal, from the surface's derivatives: a decimated low-poly carries smoothed vertex normals
	// (its baked normal map corrects the shading), and projecting by those smears the textures down its walls.
	vec3 n_face = cross(dFdx(obj_pos), dFdy(obj_pos));
	vec3 n_geo = dot(n_face, n_face) > 0.0 ? normalize(n_face) : normalize(obj_nrm);
	if (dot(n_geo, obj_nrm) < 0.0) n_geo = -n_geo;

	float edge = texture(edge_map, UV).r;
	float ao = texture(ao_map, UV).r;
	Tri tp = tri_setup(obj_pos, n_geo, paint_tile_m);
	Tri tr = tri_setup(obj_pos, n_geo, rust_tile_m);
	Tri ts = tri_setup(obj_pos, n_geo, silt_tile_m);

	// Rust. `field` crosses `cut` where a patch begins; the band just below the cut is lifting paint (primer shows).
	float cut = 1.0 - rust_cover;
	float field = rust_field(obj_pos);
	float nfine = vnoise(obj_pos / rust_fine_m + 8.1);
	float e = edge * (0.4 + 1.2 * fbm(obj_pos / 0.6 + 5.7));
	field = max(field, cut - 0.06 + 0.14 * smoothstep(edge_lo, edge_hi, e) * rust_edges * (0.6 + 0.8 * nfine));
	float crev = (1.0 - smoothstep(crevice_ao_lo, crevice_ao_hi, ao + (nfine - 0.5) * 0.25)) * rust_crevice;
	field = max(field, cut - 0.06 + 0.14 * crev);
	float m_rust = smoothstep(cut - 0.015, cut + 0.03, field);
	float m_primer = smoothstep(cut - 0.07, cut - 0.015, field) * (1.0 - m_rust) * primer_rim;
	// Runs: on walls, the rust field sampled a little way up, drawn into narrow streaks that fade downward.
	float wall = 1.0 - smoothstep(0.3, 0.7, abs(n_geo.y));
	float m_run = 0.0;
	for (int i = 1; i <= 3; i++) {
		float d = run_length_m * float(i) / 3.0;
		float above = smoothstep(cut - 0.01, cut + 0.04, rust_field(obj_pos + vec3(0.0, d, 0.0)));
		m_run = max(m_run, above * (1.0 - float(i - 1) / 3.0));
	}
	float streak = vnoise(vec3(obj_pos.x, 0.0, obj_pos.z) / run_width_m + 4.4);
	m_run *= smoothstep(0.35, 0.75, streak) * wall * rust_runs * (1.0 - m_rust);

	// Silt, as on the concrete.
	float n3 = fbm(obj_pos / silt_breakup_m + 19.1);
	float m_silt = max(smoothstep(silt_up_lo, silt_up_hi, n_geo.y + (n3 - 0.5) * 0.5) * silt_top,
			(1.0 - smoothstep(0.3, 0.75, ao + (n3 - 0.5) * 0.3)) * silt_crevice);
	m_silt = max(m_silt, silt_film * smoothstep(0.3, 0.7, n3));

	vec3 paint = paint_color.rgb * tri4(paint_detail, tp).rgb;
	paint *= 1.0 + (fbm(obj_pos / macro_m + 3.1) - 0.5) * 2.0 * macro_strength;
	vec3 rust = rust_color.rgb * tri4(rust_detail, tr).rgb * (0.75 + 0.5 * nfine);
	vec3 alb = mix(paint, primer_color.rgb * tri4(paint_detail, tp).rgb, m_primer);
	alb = mix(alb, rust, m_run * 0.7);
	alb = mix(alb, rust, m_rust);
	alb = mix(alb, tri4(silt_albedo, ts).rgb * silt_tint.rgb, m_silt);
	alb *= mix(1.0, ao, ao_darken);

	float r = paint_roughness * tri4(paint_roughness_map, tp).r;
	r = mix(r, rust_roughness * tri4(rust_roughness_map, tr).r, max(m_rust, m_run * 0.7));
	r = mix(r, tri4(silt_roughness, ts).r, m_silt);

	vec3 nd = tri_normal(paint_normal, tp, n_obj, paint_normal_strength);
	nd = normalize(mix(nd, tri_normal(rust_normal, tr, n_obj, rust_normal_strength), m_rust));
	nd = normalize(mix(nd, tri_normal(silt_normal, ts, n_obj, silt_normal_strength), m_silt));

	ALBEDO = alb;
	ROUGHNESS = clamp(r, 0.03, 1.0);
	METALLIC = rust_metallic * m_rust * (1.0 - m_silt);
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(nd, 0.0)).xyz);

	if (debug_view > 0) {
		float v = debug_view == 1 ? edge : debug_view == 2 ? ao : debug_view == 3 ? max(m_rust, m_run) : m_silt;
		ALBEDO = vec3(v);
		ROUGHNESS = 1.0;
		METALLIC = 0.0;
	}
}
