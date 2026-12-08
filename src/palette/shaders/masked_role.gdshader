shader_type spatial;
// Several palette roles on one mesh (docs/palette.md, "Masked roles"). Two RGB mask textures in the mesh's own UVs
// say where each role sits: role 0 is the base (whatever the masks leave uncovered), roles 1 to 3 are mask_a's red,
// green and blue, roles 4 to 6 are mask_b's. Colour, roughness, metallic and glow of each come from its role
// (MaskedRoleMaterial fills the arrays from the palette and the role files); the masks and this shader carry no
// colour. A baked tangent-space normal map restores the detail of the high-poly source.
// Wear follows the shared wear shader (wear_blend.gdshader), with the same maps and knobs: it rises on edges
// (edge_lo .. edge_hi of the baked edge map), is held back in occluded places (ao_protects), is broken up by an
// optional noise texture, and blends each class toward one worn surface (the worn role) by that class's gain, so
// rubber, glass and lamps can stay as they are. With no worn role the wear is off; the baked AO still shades.
// Cost: 5 texture samples per fragment (two masks, normal, AO, edges), 6 with a breakup texture.
render_mode specular_schlick_ggx;

const int ROLES = 7;

uniform sampler2D mask_a : hint_default_black, filter_linear_mipmap;
uniform sampler2D mask_b : hint_default_black, filter_linear_mipmap;
uniform sampler2D baked_normal : hint_normal, filter_linear_mipmap;
uniform sampler2D ao_map : hint_default_white, filter_linear_mipmap;
uniform sampler2D edge_map : hint_default_black, filter_linear_mipmap;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform vec4 role_albedo[ROLES] : source_color; // each role's swatch
uniform vec4 role_emission[ROLES] : source_color; // each role's glow swatch times its energy; black for none
uniform vec4 role_finish[ROLES]; // roughness, metallic, specular, wear gain

uniform bool wear_enabled = false; // true when the material names a worn role
uniform vec4 worn_albedo : source_color; // the worn role's swatch
uniform vec4 worn_finish; // the worn role's roughness, metallic, specular
uniform float edge_lo : hint_range(0.0, 1.0) = 0.15; // edge-map value where wear starts
uniform float edge_hi : hint_range(0.0, 1.0) = 0.55; // edge-map value where wear is full
uniform float edge_strength : hint_range(0.0, 1.0) = 1.0;
uniform float base_wear : hint_range(0.0, 1.0) = 0.0; // wear everywhere, before edges
uniform float ao_protects : hint_range(0.0, 1.0) = 0.6; // occluded places wear less
uniform float ao_darken : hint_range(0.0, 1.0) = 0.5; // how much the baked AO darkens the albedo
uniform sampler2D breakup : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float breakup_scale = 10.0; // breakup repeats per UV unit
uniform float breakup_strength : hint_range(0.0, 1.0) = 0.0;
uniform bool show_mask = false; // debug: draw the wear in grey

void fragment() {
	vec3 a = texture(mask_a, UV).rgb;
	vec3 b = texture(mask_b, UV).rgb;
	float w[ROLES];
	w[1] = a.r;
	w[2] = a.g;
	w[3] = a.b;
	w[4] = b.r;
	w[5] = b.g;
	w[6] = b.b;
	float covered = a.r + a.g + a.b + b.r + b.g + b.b;
	w[0] = max(1.0 - covered, 0.0);
	float total = w[0] + covered;
	vec3 albedo = vec3(0.0);
	vec3 emission = vec3(0.0);
	vec4 finish = vec4(0.0);
	for (int i = 0; i < ROLES; i++) {
		float k = w[i] / total;
		albedo += role_albedo[i].rgb * k;
		emission += role_emission[i].rgb * k;
		finish += role_finish[i] * k;
	}

	float ao = texture(ao_map, UV).r;
	float wear = 0.0;
	if (wear_enabled) {
		wear = smoothstep(edge_lo, edge_hi, texture(edge_map, UV).r) * edge_strength;
		wear *= mix(1.0, ao, ao_protects);
		if (breakup_strength > 0.0) {
			wear += (texture(breakup, UV * breakup_scale).r - 0.5) * 2.0 * breakup_strength * wear;
		}
		wear = clamp(max(wear, base_wear), 0.0, 1.0) * finish.w;
	}

	ALBEDO = mix(albedo, worn_albedo.rgb, wear) * mix(1.0, ao, ao_darken);
	EMISSION = emission * (1.0 - wear);
	ROUGHNESS = mix(finish.x, worn_finish.x, wear);
	METALLIC = mix(finish.y, worn_finish.y, wear);
	SPECULAR = mix(finish.z, worn_finish.z, wear);
	AO = ao;
	NORMAL_MAP = texture(baked_normal, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;

	if (show_mask) {
		ALBEDO = vec3(wear);
		EMISSION = vec3(0.0);
		METALLIC = 0.0;
		ROUGHNESS = 1.0;
	}
}
