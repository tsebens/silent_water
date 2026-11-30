shader_type spatial;
// The hydrothermal vent surface (#1305): dark mineral rock, rust, ochre and pale yellow sulphide staining in bands near
// the top of a chimney, and the rock layer's greyscale detail projected in world space (triplanar), so it matches the
// rocks and the floor whatever the instance's rotation or scale. A world role: directional light is scaled by
// absorb(depth of the fragment), spot and omni lights are not, environment ambient is replaced by the preset's ambient
// (world_role.gdshader). It never emits. All colours are uniforms set from palette swatches by VentMaterial.
render_mode ambient_light_disabled, specular_schlick_ggx;

#include "res://src/world/water_light.gdshaderinc"

global uniform vec3 world_ambient;

uniform vec3 tint_rock : source_color;
uniform vec3 tint_base : source_color;
uniform vec3 tint_rust : source_color;
uniform vec3 tint_ochre : source_color;
uniform vec3 tint_sulphide : source_color;
uniform sampler2D detail_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
// Metres per repeat of the detail textures.
uniform float detail_scale_m = 2.0;
uniform float normal_strength = 1.0;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
// Staining reaches this far down from the top, as a fraction of the shape's height.
uniform float band_reach : hint_range(0.0, 1.0) = 0.8;
// Local height of the foot and of the top of the shape; set per instance by VentScene.
instance uniform float foot_y = 0.0;
instance uniform float top_y = 1.0;

varying float depth_m;
varying vec3 w_pos;
varying vec3 w_normal;
varying vec3 l_pos;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	depth_m = -(dot(world_depth_row.xyz, p) + world_depth_row.w);
	w_pos = p;
	w_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	l_pos = VERTEX;
}

void fragment() {
	vec3 n = abs(w_normal);
	n /= max(n.x + n.y + n.z, 0.0001);
	vec2 s = vec2(1.0 / detail_scale_m);
	float d = texture(detail_tex, w_pos.zy * s).r * n.x + texture(detail_tex, w_pos.xz * s).r * n.y + texture(detail_tex, w_pos.xy * s).r * n.z;

	// Dark rock with a slightly lighter foot, then the bands counted down from the top: pale sulphide, ochre, rust.
	float h = clamp((l_pos.y - foot_y) / max(top_y - foot_y, 0.001), 0.0, 1.0);
	vec3 col = mix(tint_base, tint_rock, smoothstep(0.0, 0.15, h));
	float down = (1.0 - h) / max(band_reach, 0.001) + (d - 0.5) * 0.25;
	col = mix(col, tint_rust, (1.0 - smoothstep(0.4, 0.75, down)) * 0.9);
	col = mix(col, tint_ochre, 1.0 - smoothstep(0.22, 0.4, down));
	col = mix(col, tint_sulphide, 1.0 - smoothstep(0.1, 0.22, down));
	ALBEDO = col * (0.7 + 0.6 * d);
	ROUGHNESS = roughness;
	SPECULAR = 0.02;

	// The detail normal map bends the surface normal in world axes.
	vec2 tx = texture(normal_tex, w_pos.zy * s).xy * 2.0 - 1.0;
	vec2 ty = texture(normal_tex, w_pos.xz * s).xy * 2.0 - 1.0;
	vec2 tz = texture(normal_tex, w_pos.xy * s).xy * 2.0 - 1.0;
	vec3 t = vec3(0.0, tx.y, tx.x) * n.x + vec3(ty.x, 0.0, ty.y) * n.y + vec3(tz.x, tz.y, 0.0) * n.z;
	vec3 n_world = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	n_world = normalize(n_world - t * normal_strength);
	NORMAL = normalize(mat3(VIEW_MATRIX) * n_world);

	// No emission of its own: only the preset's ambient, absorbed like the sun.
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
