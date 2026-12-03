shader_type spatial;
// Shared wear shader (starter, from the look-dev work, #2128): blends a "base" surface (paint) and a "worn" surface (polished metal) by masks baked
// in Blender from a high-poly mesh (tools/lookdev/bake_wear_maps.py; each asset keeps its maps in its own maps/ folder, see assets/palette/README.md). Everything is sampled through the mesh's UVs:
// the baked maps at UV, the surface textures at UV * tile (Smart UV Project keeps one texel density across islands).
//   edge_map: 0 on open faces, 1 on edges and corners (concave creases too: ao_protects keeps those from wearing).
//   ao_map: ambient occlusion, 1 open, 0 enclosed.
//   baked_normal: tangent-space normal from the high-poly (keeps the fillets' shading on decimated meshes).
// Wear rises on edges (edge_lo .. edge_hi of the edge map), is held back in occluded places (ao_protects), and is
// broken up by an optional noise texture. Tune everything in the Inspector; nothing here is final.
render_mode specular_schlick_ggx;

group_uniforms baked;
uniform sampler2D baked_normal : hint_normal, filter_linear_mipmap;
uniform sampler2D ao_map : hint_default_white, filter_linear_mipmap;
uniform sampler2D edge_map : hint_default_black, filter_linear_mipmap;
uniform float baked_normal_strength : hint_range(0.0, 2.0) = 1.0;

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
uniform sampler2D worn_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D worn_roughness_map : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform bool use_worn_roughness_map = false;
uniform float worn_roughness : hint_range(0.0, 1.0) = 0.3;
uniform float worn_metallic : hint_range(0.0, 1.0) = 1.0;

group_uniforms wear;
uniform float tile = 6.0;                                     // surface texture repeats per UV unit
uniform float edge_lo : hint_range(0.0, 1.0) = 0.15;          // edge-map value where wear starts
uniform float edge_hi : hint_range(0.0, 1.0) = 0.55;          // edge-map value where wear is full
uniform float edge_strength : hint_range(0.0, 1.0) = 1.0;
uniform float base_wear : hint_range(0.0, 1.0) = 0.0;         // wear everywhere, before edges
uniform float ao_protects : hint_range(0.0, 1.0) = 0.6;       // occluded places wear less
uniform sampler2D breakup : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float breakup_scale = 1.7;
uniform float breakup_strength : hint_range(0.0, 1.0) = 0.0;
uniform float ao_darken : hint_range(0.0, 1.0) = 0.5;         // how much the baked AO darkens the albedo
uniform bool show_mask = false;                               // debug: draw the wear mask in grey

vec3 unpack(vec4 t) { return t.xyz * 2.0 - 1.0; }

void fragment() {
	vec2 st = UV * tile;
	float edge = texture(edge_map, UV).r;
	float ao = texture(ao_map, UV).r;
	float wear = smoothstep(edge_lo, edge_hi, edge) * edge_strength;
	wear *= mix(1.0, ao, ao_protects);
	wear += (texture(breakup, st * breakup_scale).r - 0.5) * 2.0 * breakup_strength * wear;
	wear = clamp(max(wear, base_wear), 0.0, 1.0);

	vec3 a_base = base_color.rgb * texture(base_albedo, st).rgb;
	vec3 a_worn = worn_color.rgb * texture(worn_albedo, st).rgb;
	ALBEDO = mix(a_base, a_worn, wear) * mix(1.0, ao, ao_darken);
	ROUGHNESS = mix(base_roughness * (use_base_roughness_map ? texture(base_roughness_map, st).r : 1.0), worn_roughness * (use_worn_roughness_map ? texture(worn_roughness_map, st).r : 1.0), wear);
	METALLIC = mix(base_metallic, worn_metallic, wear);
	AO = ao;

	// Baked normal (shape) and surface detail (base or worn), both tangent-space in the same UVs: whiteout blend.
	vec3 nb = unpack(texture(baked_normal, UV));
	nb.xy *= baked_normal_strength;
	vec3 nd = mix(unpack(texture(base_normal, st)), unpack(texture(worn_normal, st)), wear);
	NORMAL_MAP = normalize(vec3(nb.xy + nd.xy, nb.z * nd.z)) * 0.5 + 0.5;

	if (show_mask) {
		ALBEDO = vec3(wear);
		METALLIC = 0.0;
		ROUGHNESS = 1.0;
	}
}
