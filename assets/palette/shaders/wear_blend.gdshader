shader_type spatial;
// Shared wear shader (starter, from the look-dev work, #2128): blends a "base" surface (paint) and a "worn" surface (polished metal) by masks baked
// in Blender from a high-poly mesh (tools/lookdev/bake_wear_maps.py; each asset keeps its maps in its own maps/ folder, see assets/palette/README.md). Everything is sampled through the mesh's UVs:
// the baked maps at UV, the surface textures at UV * tile (Smart UV Project keeps one texel density across islands).
//   edge_map: 0 on open faces, 1 on edges and corners (concave creases too: ao_protects keeps those from wearing).
//   ao_map: ambient occlusion, 1 open, 0 enclosed.
//   baked_normal: tangent-space normal from the high-poly (keeps the fillets' shading on decimated meshes).
// Geometry built at load carries its masks in the mesh instead (masks_from_mesh), with UVs in metres.
// The worn surface is the same worn metal the sub's coats wear down to (edge_wear_paint.gdshader, #2388): a library
// surface laid on in model space (two planes per fragment), its base colour read as brightness (divided by
// worn_albedo_mean) and tinted by worn_color, fully metallic. The paint fades into it across the edge band.
// Wear rises on edges (edge_lo .. edge_hi of the edge map), is held back in occluded places (ao_protects), and is
// broken up by procedural noise (breakup_strength). Tune everything in the Inspector; nothing here is final.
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
uniform vec4 base_color : source_color = vec4(0.42, 0.44, 0.46, 1.0);
uniform sampler2D base_albedo : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D base_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D base_roughness_map : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform bool use_base_roughness_map = false;
uniform float base_roughness : hint_range(0.0, 1.0) = 0.7;
uniform float base_metallic : hint_range(0.0, 1.0) = 0.0;

group_uniforms worn;
uniform vec4 worn_color : source_color = vec4(0.78, 0.78, 0.76, 1.0);
uniform sampler2D worn_albedo : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float worn_albedo_mean : hint_range(0.05, 1.0) = 0.8;   // mean brightness of worn_albedo, so worn_color sets the tone
uniform float worn_metres_per_repeat = 1.0;                     // size of one repeat of the worn surface, in model space
uniform sampler2D worn_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D worn_roughness_map : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform bool use_worn_roughness_map = false;
uniform float worn_roughness : hint_range(0.0, 2.0) = 1.0;       // scales the worn surface's roughness map (or is the roughness, without one)
uniform float worn_metallic : hint_range(0.0, 1.0) = 1.0;

group_uniforms wear;
uniform float tile = 6.0;                                     // surface texture repeats per UV unit
uniform float edge_lo : hint_range(0.0, 1.0) = 0.15;          // edge-map value where wear starts
uniform float edge_hi : hint_range(0.0, 1.0) = 0.55;          // edge-map value where wear is full
uniform float edge_strength : hint_range(0.0, 1.0) = 1.0;
uniform float base_wear : hint_range(0.0, 1.0) = 0.0;         // wear everywhere, before edges
uniform float ao_protects : hint_range(0.0, 1.0) = 0.6;       // occluded places wear less
uniform float breakup_scale = 3.0;                            // noise cells per UV unit (before tile)
uniform float breakup_strength : hint_range(0.0, 1.0) = 0.6;  // noise breakup of the wear mask; 0 = off, on by default so wear is patchy
uniform float ao_darken : hint_range(0.0, 1.0) = 0.5;         // how much the baked AO darkens the albedo
uniform bool show_mask = false;                               // debug: draw the wear mask in grey

#include "res://assets/palette/shaders/biplanar.gdshaderinc"

varying vec3 model_pos;
varying vec3 model_nrm;

// The edge and AO masks a face carries in UV2 and COLOR (see mesh_masks).
vec2 mesh_masks(vec2 d, vec4 c) {
	float e = mesh_edge_peak * max(c.r * exp(-d.x / mesh_edge_m), c.g * exp(-d.y / mesh_edge_m));
	float o = 1.0 - mesh_ao_depth * max(c.b * exp(-d.x / mesh_ao_m), c.a * exp(-d.y / mesh_ao_m));
	return vec2(e, o);
}

void vertex() {
	model_pos = VERTEX;
	model_nrm = NORMAL;
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Value noise with two octaves, 0..1.
float value_noise(vec2 p) {
	float total = 0.0;
	float amp = 0.65;
	for (int i = 0; i < 2; i++) {
		vec2 c = floor(p);
		vec2 f = fract(p);
		f = f * f * (3.0 - 2.0 * f);
		float v = mix(mix(hash21(c), hash21(c + vec2(1.0, 0.0)), f.x), mix(hash21(c + vec2(0.0, 1.0)), hash21(c + vec2(1.0, 1.0)), f.x), f.y);
		total += v * amp;
		p *= 2.13;
		amp *= 0.35;
	}
	return total / 0.8775;
}

vec3 unpack(vec4 t) { return t.xyz * 2.0 - 1.0; }

void fragment() {
	vec2 st = UV * tile;
	float edge = texture(edge_map, UV).r;
	float ao = texture(ao_map, UV).r;
	if (masks_from_mesh) {
		vec2 mm = mesh_masks(UV2, COLOR);
		edge = mm.x;
		ao = mm.y;
	}
	float wear = smoothstep(edge_lo, edge_hi, edge) * edge_strength;
	wear *= mix(1.0, ao, ao_protects);
	wear += (value_noise(UV * breakup_scale * tile) - 0.5) * 2.0 * breakup_strength * wear;
	wear = clamp(max(wear, base_wear), 0.0, 1.0);

	// The worn metal, in model space on the two planes that face the surface most squarely.
	vec3 p = model_pos / worn_metres_per_repeat;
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
	float worn_l = dot(textureGrad(worn_albedo, uv_a, dax, day).rgb * w.x + textureGrad(worn_albedo, uv_b, dbx, dby).rgb * w.y, vec3(0.2126, 0.7152, 0.0722));
	float worn_r = use_worn_roughness_map ? textureGrad(worn_roughness_map, uv_a, dax, day).r * w.x + textureGrad(worn_roughness_map, uv_b, dbx, dby).r * w.y : 1.0;
	vec2 worn_na = textureGrad(worn_normal, uv_a, dax, day).xy * 2.0 - 1.0;
	vec2 worn_nb = textureGrad(worn_normal, uv_b, dbx, dby).xy * 2.0 - 1.0;

	vec3 a_base = base_color.rgb * texture(base_albedo, st).rgb * mix(1.0, ao, ao_darken);
	vec3 a_worn = worn_color.rgb * (worn_l / worn_albedo_mean);
	ALBEDO = mix(a_base, a_worn, wear);
	ROUGHNESS = clamp(mix(base_roughness * (use_base_roughness_map ? texture(base_roughness_map, st).r : 1.0), worn_roughness * worn_r, wear), 0.03, 1.0);
	METALLIC = mix(base_metallic, worn_metallic, wear);
	AO = ao;

	// The worn metal's grain lives in model space: add it to the mesh normal by the wear. The baked normal (shape) and
	// the paint's surface detail are tangent-space in the same UVs (whiteout blend); the paint's detail fades with wear.
	vec3 grain = vec3(0.0);
	grain[ma.y] += worn_na.x * w.x;
	grain[ma.z] += worn_na.y * w.x;
	grain[me.y] += worn_nb.x * w.y;
	grain[me.z] += worn_nb.y * w.y;
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * grain) * wear);
	vec3 nb = masks_from_mesh ? vec3(0.0, 0.0, 1.0) : unpack(texture(baked_normal, UV));
	nb.xy *= baked_normal_strength;
	vec3 nd = mix(unpack(texture(base_normal, st)), vec3(0.0, 0.0, 1.0), wear);
	NORMAL_MAP = normalize(vec3(nb.xy + nd.xy, nb.z * nd.z)) * 0.5 + 0.5;

	if (show_mask) {
		ALBEDO = vec3(wear);
		METALLIC = 0.0;
		ROUGHNESS = 1.0;
	}
}
