shader_type spatial;
// Several palette roles on one mesh (docs/palette.md, "Masked roles"). Two RGB mask textures in the mesh's own UVs
// say where each role sits: role 0 is the base (whatever the masks leave uncovered), roles 1 to 3 are mask_a's red,
// green and blue, roles 4 to 6 are mask_b's. Colour, roughness, metallic and glow of each come from its role
// (MaskedRoleMaterial fills the arrays from the palette and the role files); the masks and this shader carry no
// colour. A baked tangent-space normal map restores the detail of the high-poly source.
// Cost: 3 texture samples per fragment (two masks and the normal map).
render_mode specular_schlick_ggx;

const int ROLES = 7;

uniform sampler2D mask_a : hint_default_black, filter_linear_mipmap;
uniform sampler2D mask_b : hint_default_black, filter_linear_mipmap;
uniform sampler2D baked_normal : hint_normal, filter_linear_mipmap;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform vec4 role_albedo[ROLES] : source_color; // each role's swatch
uniform vec4 role_emission[ROLES] : source_color; // each role's glow swatch times its energy; black for none
uniform vec4 role_finish[ROLES]; // roughness, metallic, specular, unused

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
	ALBEDO = albedo;
	EMISSION = emission;
	ROUGHNESS = finish.x;
	METALLIC = finish.y;
	SPECULAR = finish.z;
	NORMAL_MAP = texture(baked_normal, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
}
