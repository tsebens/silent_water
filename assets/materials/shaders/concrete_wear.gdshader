shader_type spatial;
// Layered concrete (#2373, the power plant's kiln trial). Four surfaces, each a generated set in
// assets/palette/textures/concrete_<kind>/ (albedo, normal, roughness, height; tools/kiln_spike/plant/concrete_gen.py):
//   base       the cast face: steel-panel formed, board-marked or smooth (whichever set the material gives it)
//   weathered  the cement skin eroded into pits and pinholes: flat faces weather this way, in broad patches
//   broken     a spalled, cracked fracture, lighter than the face: arrises and corners break this way (Tristan,
//              2026-12-10: faces pit and roughen, edges crack, spall and turn lighter)
//   silt     silt and biofilm: on top faces, in crevices, a thin film everywhere
// Masks come from maps baked from a bevelled high-poly (tools/kiln_spike/plant/prep_bake_bpy.py, then cadkit's baker),
// sampled at UV: edge_map (1 on convex edges, 0 on faces and in creases), ao_map (1 open, 0 enclosed), baked_normal.
// Geometry built at load carries its masks in the mesh instead (masks_from_mesh).
// The surface sets are sampled triplanar in OBJECT space (the world moves round the sub, so world space would swim),
// one tile per `tile_m` metres (the base set per `base_tile_m`), with the image's up along +Y on walls so board marks run level.
// Every layer meets the one below by height (the layer's own height texture), so the weathering shows first where the
// cast face is low, and silt fills pits before it covers peaks. Tune everything in the Inspector; nothing is final.
render_mode specular_schlick_ggx;

group_uniforms baked;
uniform sampler2D baked_normal : hint_normal, filter_linear_mipmap;
uniform sampler2D ao_map : hint_default_white, filter_linear_mipmap;
uniform sampler2D edge_map : hint_default_black, filter_linear_mipmap;
uniform float baked_normal_strength : hint_range(0.0, 2.0) = 1.0;

group_uniforms mesh_masks;
// Masks from the mesh, not the baked maps, for geometry built at load (a swept tunnel run, #2471). On each face, UV2
// holds the distance (m) to the two section edges that bound it, and COLOR whether each is convex (r, g: an arris,
// which wears) or concave (b, a: a crease, which occludes), 0..1 by how sharp. The baked normal is flat.
uniform bool masks_from_mesh = false;
uniform float mesh_edge_peak : hint_range(0.0, 1.0) = 0.6;     // edge mask on the arris (a baked map's is ~0.6)
uniform float mesh_edge_m = 0.11;                              // its fall-off across the face, metres (0.1 at 20 cm)
uniform float mesh_ao_depth : hint_range(0.0, 1.0) = 0.5;     // occlusion in a crease
uniform float mesh_ao_m = 0.3;                                 // its fall-off across the face, metres

group_uniforms base;
uniform vec4 base_tint : source_color = vec4(1.0);
uniform sampler2D base_albedo : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_height : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

group_uniforms weathered;
uniform vec4 weathered_tint : source_color = vec4(1.0);
uniform sampler2D weathered_albedo : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weathered_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weathered_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weathered_height : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

group_uniforms broken;
uniform vec4 broken_tint : source_color = vec4(1.0);
uniform sampler2D broken_albedo : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D broken_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D broken_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D broken_height : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

group_uniforms silt;
uniform vec4 silt_tint : source_color = vec4(1.0);
uniform sampler2D silt_albedo : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D silt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D silt_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D silt_height : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

group_uniforms wear;
uniform float tile_m = 2.0;                                    // metres per repeat of the weathered, broken and silt sets
uniform float base_tile_m = 2.0;                               // metres per repeat of the base set (4.8 for steel panels)
uniform float triplanar_sharpness : hint_range(1.0, 16.0) = 6.0;
uniform float weather_cover : hint_range(0.0, 1.0) = 0.45;     // share of the faces that have weathered
uniform float weather_amount : hint_range(0.0, 1.0) = 0.9;
uniform float weather_m = 2.5;                                 // size of the weathered patches, metres
uniform float broken_lo : hint_range(0.0, 1.0) = 0.015;        // edge-map value where an arris starts to break (the
uniform float broken_hi : hint_range(0.0, 1.0) = 0.1;          // wide mask is ~0.6 at the arris, 0.1 at 20 cm, 0.03 at 30 cm)
uniform float broken_jag : hint_range(0.0, 1.0) = 0.7;         // fine noise on the broken band's boundary: ragged, not ruled
uniform float broken_jag_m = 0.07;                             // size of that noise, metres
uniform float broken_chunk : hint_range(0.0, 1.0) = 0.5;       // how much the spall's own height shapes the boundary
uniform float broken_amount : hint_range(0.0, 1.0) = 1.0;
uniform float broken_patch : hint_range(0.0, 1.0) = 0.8;       // share of the edges that are broken at all
uniform float breakup_m = 1.4;                                 // size of the noise that breaks the wear up, metres
uniform float breakup_strength : hint_range(0.0, 1.0) = 0.85;
uniform float height_blend : hint_range(0.0, 1.0) = 0.35;      // how much a layer's height decides where it shows

group_uniforms silt_masks;
uniform float silt_top : hint_range(0.0, 1.0) = 0.85;          // on faces that look up
uniform float silt_crevice : hint_range(0.0, 1.0) = 0.6;       // where the AO is low
uniform float silt_film : hint_range(0.0, 1.0) = 0.12;         // a thin film everywhere
uniform float silt_up_lo : hint_range(-1.0, 1.0) = 0.35;       // normal.y where silt starts to settle
uniform float silt_up_hi : hint_range(-1.0, 1.0) = 0.85;
uniform float silt_ao_lo : hint_range(0.0, 1.0) = 0.3;         // AO below which crevices fill
uniform float silt_ao_hi : hint_range(0.0, 1.0) = 0.75;
uniform float silt_breakup_m = 3.0;

group_uniforms shading;
uniform float ao_darken : hint_range(0.0, 1.0) = 0.65;
uniform float macro_m = 9.0;                                   // large, faint albedo variation (hides repeats), metres
uniform float macro_strength : hint_range(0.0, 0.5) = 0.12;
uniform float detail_normal_strength : hint_range(0.0, 2.0) = 1.0;   // all surface sets
uniform float base_normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float weathered_normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float broken_normal_strength : hint_range(0.0, 2.0) = 0.3;  // the spall's relief is deep: at full strength its facets turned from the light read dark
uniform float silt_normal_strength : hint_range(0.0, 2.0) = 0.6;
// The weathered and broken layers' relief fluctuates over a surface: a noise field scales each one's normal strength
// between relief_min and relief_max (times its own strength), so pitting and spalling run from faint to deep.
uniform float relief_vary : hint_range(0.0, 1.0) = 1.0;        // 0 = even relief everywhere
uniform float relief_min : hint_range(0.0, 2.0) = 0.15;
uniform float relief_max : hint_range(0.0, 4.0) = 2.2;
uniform float relief_m = 1.6;                                  // size of the relief field's patches, metres
uniform int debug_view : hint_range(0, 5) = 0;                 // 1 edge, 2 ao, 3 weathered, 4 broken, 5 silt

varying vec3 obj_pos;
varying vec3 obj_nrm;

// The edge and AO masks a face carries in UV2 and COLOR (see mesh_masks).
vec2 mesh_masks(vec2 d, vec4 c) {
	float e = mesh_edge_peak * max(c.r * exp(-d.x / mesh_edge_m), c.g * exp(-d.y / mesh_edge_m));
	float o = 1.0 - mesh_ao_depth * max(c.b * exp(-d.x / mesh_ao_m), c.a * exp(-d.y / mesh_ao_m));
	return vec2(e, o);
}

void vertex() {
	obj_pos = VERTEX;
	obj_nrm = NORMAL;
}

// ---- noise (object space, 3D value noise)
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

// ---- triplanar sampling: X plane (z, y), Y plane (x, z), Z plane (x, y); image up = +y on walls, +z on tops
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

// Layer `top` over a surface of height `h_below`, by mask `m` (0..1) and the layer's own height `h_top`.
float height_mix(float m, float h_top, float h_below) {
	float bias = (h_top - h_below) * height_blend * 2.0;
	return smoothstep(0.0, 0.25, m + bias - (1.0 - m) * 0.25) * step(0.001, m);
}

void fragment() {
	// Baked shape normal, tangent space -> view -> object.
	vec3 nb = masks_from_mesh ? vec3(0.0, 0.0, 1.0) : texture(baked_normal, UV).xyz * 2.0 - 1.0;
	nb.xy *= baked_normal_strength;
	vec3 nb_view = normalize(TANGENT * nb.x + BINORMAL * nb.y + NORMAL * nb.z);
	vec3 n_obj = normalize((inverse(MODEL_MATRIX) * INV_VIEW_MATRIX * vec4(nb_view, 0.0)).xyz);
	vec3 n_geo = normalize(obj_nrm);

	float edge = texture(edge_map, UV).r;
	float ao = texture(ao_map, UV).r;
	if (masks_from_mesh) {
		vec2 mm = mesh_masks(UV2, COLOR);
		edge = mm.x;
		ao = mm.y;
	}
	Tri t = tri_setup(obj_pos, n_geo, tile_m);
	Tri tb = tri_setup(obj_pos, n_geo, base_tile_m);

	float n1 = fbm(obj_pos / breakup_m);
	float n2 = fbm(obj_pos / (breakup_m * 0.45) + 5.7);
	float n3 = fbm(obj_pos / silt_breakup_m + 19.1);

	// Masks. Arrises break: the noise scales the edge mask, so the broken band widens, narrows and stops along an edge
	// rather than framing it. Faces weather in broad noise patches, held off the arrises (which break instead).
	float patchy = smoothstep(1.0 - broken_patch - 0.08, 1.0 - broken_patch + 0.08, n1);
	float e_b = edge * mix(1.0, 0.15 + 1.9 * n2 * n2, breakup_strength);
	// A ragged boundary: fine noise (two octaves) and the spall's own height push it in and out, only near an arris.
	float nf = vnoise(obj_pos / broken_jag_m + 2.9) * 0.65 + vnoise(obj_pos / (broken_jag_m * 0.37) + 8.1) * 0.35;
	float near = smoothstep(0.002, broken_lo, edge);
	e_b += ((nf - 0.5) * broken_jag + (tri4(broken_height, t).r - 0.5) * broken_chunk) * broken_hi * 1.6 * near;
	float m_broken = smoothstep(broken_lo, broken_hi, e_b) * broken_amount * patchy;
	float n_w = fbm(obj_pos / weather_m + 7.3);
	float m_weathered = smoothstep(1.0 - weather_cover - 0.12, 1.0 - weather_cover + 0.12, n_w) * weather_amount;
	m_weathered *= 1.0 - smoothstep(broken_lo * 0.5, broken_hi, edge);
	float up = n_geo.y;
	float m_silt = max(smoothstep(silt_up_lo, silt_up_hi, up + (n3 - 0.5) * 0.5) * silt_top,
			(1.0 - smoothstep(silt_ao_lo, silt_ao_hi, ao + (n3 - 0.5) * 0.3)) * silt_crevice);
	m_silt = max(m_silt, silt_film * smoothstep(0.3, 0.7, n3));

	// Heights (0..1 over each set's range; 0.5 is the set's mean plane).
	float h_base = tri4(base_height, tb).r;
	float h_weathered = tri4(weathered_height, t).r;
	float h_broken = tri4(broken_height, t).r;
	float h_silt = tri4(silt_height, t).r;

	float w_weathered = height_mix(m_weathered, h_weathered, h_base);
	float h1 = mix(h_base, h_weathered, w_weathered);
	float w_broken = height_mix(m_broken, h_broken, h1);
	float h2 = mix(h1, h_broken, w_broken);
	float w_silt = height_mix(m_silt, 1.0 - h2 + (h_silt - 0.5), h2);    // silt fills the low places first

	vec3 alb = tri4(base_albedo, tb).rgb * base_tint.rgb;
	alb = mix(alb, tri4(weathered_albedo, t).rgb * weathered_tint.rgb, w_weathered);
	alb = mix(alb, tri4(broken_albedo, t).rgb * broken_tint.rgb, w_broken);
	alb = mix(alb, tri4(silt_albedo, t).rgb * silt_tint.rgb, w_silt);
	float macro = fbm(obj_pos / macro_m + 3.1);
	alb *= 1.0 + (macro - 0.5) * 2.0 * macro_strength;
	alb *= mix(1.0, ao, ao_darken);

	float r = tri4(base_roughness, tb).r;
	r = mix(r, tri4(weathered_roughness, t).r, w_weathered);
	r = mix(r, tri4(broken_roughness, t).r, w_broken);
	r = mix(r, tri4(silt_roughness, t).r, w_silt);

	// Relief fields: separate for the two layers, contrasty so there are deep patches and nearly smooth ones.
	float rv_w = mix(1.0, mix(relief_min, relief_max, smoothstep(0.3, 0.7, fbm(obj_pos / relief_m + 41.7))), relief_vary);
	float rv_b = mix(1.0, mix(relief_min, relief_max, smoothstep(0.3, 0.7, fbm(obj_pos / (relief_m * 0.6) + 63.2))), relief_vary);
	vec3 nd = tri_normal(base_normal, tb, n_obj, detail_normal_strength * base_normal_strength);
	nd = normalize(mix(nd, tri_normal(weathered_normal, t, n_obj, detail_normal_strength * weathered_normal_strength * rv_w), w_weathered));
	nd = normalize(mix(nd, tri_normal(broken_normal, t, n_obj, detail_normal_strength * broken_normal_strength * rv_b), w_broken));
	nd = normalize(mix(nd, tri_normal(silt_normal, t, n_obj, detail_normal_strength * silt_normal_strength), w_silt));

	ALBEDO = alb;
	ROUGHNESS = clamp(r, 0.0, 1.0);
	METALLIC = 0.0;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(nd, 0.0)).xyz);

	if (debug_view > 0) {
		float v = debug_view == 1 ? edge : debug_view == 2 ? ao : debug_view == 3 ? w_weathered : debug_view == 4 ? w_broken : w_silt;
		ALBEDO = vec3(v);
		ROUGHNESS = 1.0;
	}
}
