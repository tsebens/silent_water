shader_type spatial;
// A world role's surface (docs/palette.md): what Godot's "Convert to ShaderMaterial" gives for the equivalent
// StandardMaterial3D, plus the water's absorption of the sun (#875). Directional light is scaled by absorb(depth of the
// fragment); spot and omni lights are not. Environment ambient is off and replaced by the preset's ambient colour times
// absorb(depth). The two markers below are filled in by WorldRoleMaterial (double sided, translucent).
render_mode ambient_light_disabled, specular_schlick_ggx; // RENDER_MODES

#include "res://src/world/water_light.gdshaderinc"

// The active preset's ambient colour at the surface (colour times energy).
global uniform vec3 world_ambient;

uniform vec4 albedo : source_color = vec4(1.0);
uniform vec4 stripe_albedo : source_color = vec4(1.0);
uniform float stripe_period = 0.0; // metres for one full stripe pair; 0 = no stripes
uniform bool vertex_colors = false;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.5;
uniform bool emissive = false;
uniform vec4 emission : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 1.0;
uniform float opacity = 1.0;

// Optional surface (RoleSurface): triplanar detail, normal and roughness maps in rest-pose space. Off, none of it runs.
uniform bool use_surface = false;
uniform sampler2D surface_detail : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D surface_normal : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D surface_roughness : repeat_enable, filter_linear_mipmap;
uniform float surface_tiling = 1.0; // metres per repeat
uniform float detail_strength : hint_range(0.0, 1.0) = 1.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float roughness_strength : hint_range(0.0, 1.0) = 1.0;
uniform vec3 surface_axis = vec3(0.0); // rest-pose axis the maps' +V follows; zero = unrotated

// Optional pattern (WorldRoleMaterial.pattern): a mask blends the albedo toward a second swatch. Mode 0 = mask texture,
// 1 = gradient along a rest-pose axis, 2 = both multiplied. Off, none of it runs.
uniform bool use_pattern = false;
uniform vec4 pattern_albedo : source_color = vec4(1.0);
uniform int pattern_mode = 0;
uniform sampler2D surface_mask : repeat_enable, filter_linear_mipmap;
uniform float pattern_contrast : hint_range(0.0, 20.0) = 1.0;
uniform float pattern_threshold : hint_range(0.0, 1.0) = 0.5;
uniform vec3 pattern_axis = vec3(0.0, 1.0, 0.0);
uniform float pattern_offset = 0.0; // metres along the axis where the gradient is half way
uniform float pattern_softness = 0.1; // metres over which the gradient fades

varying float depth_m;
varying vec3 stripe_pos;
varying vec3 rest_pos;
varying vec3 rest_n;

// A tangent-space normal sample, its slope scaled by `strength`.
vec3 unpack_normal(vec4 tex, float strength) {
	return (tex.xyz * 2.0 - 1.0) * vec3(strength, strength, 1.0);
}

// Rotates a projection plane's coordinates so the texture's +V follows `axis` (already reduced to the plane).
// Returns the rotated coordinates; `rot` receives the plane-to-texture basis (columns: texture U, V in plane space).
vec2 orient_uv(vec2 p, vec2 axis, out mat2 rot) {
	rot = mat2(1.0);
	float l = length(axis);
	if (l > 1e-3) {
		vec2 v = axis / l;
		rot = mat2(vec2(v.y, -v.x), v);
	}
	return p * rot;
}

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	depth_m = -(dot(world_depth_row.xyz, p) + world_depth_row.w);
	stripe_pos = p;
	// Rest-pose position from UV (x, y) and UV2 (z); a mesh without them falls back to object space.
	bool has_rest = abs(UV.x) + abs(UV.y) + abs(UV2.x) > 0.0;
	rest_pos = has_rest ? vec3(UV.x, UV.y, UV2.x) : VERTEX;
	rest_n = NORMAL;
}

void fragment() {
	vec4 base = albedo;
	if (vertex_colors) {
		base *= COLOR;
	}
	if (stripe_period > 0.0) {
		float s = fract((stripe_pos.x + stripe_pos.y + stripe_pos.z) / stripe_period);
		base = s < 0.5 ? albedo : stripe_albedo;
	}
	float rough = roughness;
	if (use_pattern) {
		vec3 pw = pow(abs(rest_n), vec3(4.0));
		pw /= (pw.x + pw.y + pw.z + 1e-5);
		float m = 1.0;
		if (pattern_mode != 1) {
			mat2 mr;
			vec2 mx = orient_uv(rest_pos.zy, surface_axis.zy, mr) / surface_tiling;
			vec2 my = orient_uv(rest_pos.xz, surface_axis.xz, mr) / surface_tiling;
			vec2 mz = orient_uv(rest_pos.xy, surface_axis.xy, mr) / surface_tiling;
			m = texture(surface_mask, mx).r * pw.x + texture(surface_mask, my).r * pw.y + texture(surface_mask, mz).r * pw.z;
		}
		if (pattern_mode != 0) {
			float g = smoothstep(pattern_offset - pattern_softness, pattern_offset + pattern_softness, dot(rest_pos, normalize(pattern_axis)));
			m *= g;
		}
		m = clamp((m - pattern_threshold) * pattern_contrast + 0.5, 0.0, 1.0);
		base.rgb = mix(base.rgb, pattern_albedo.rgb, m);
	}
	if (use_surface) {
		vec3 w = pow(abs(rest_n), vec3(4.0));
		w /= (w.x + w.y + w.z + 1e-5);
		mat2 rx;
		mat2 ry;
		mat2 rz;
		vec2 uvx = orient_uv(rest_pos.zy, surface_axis.zy, rx) / surface_tiling;
		vec2 uvy = orient_uv(rest_pos.xz, surface_axis.xz, ry) / surface_tiling;
		vec2 uvz = orient_uv(rest_pos.xy, surface_axis.xy, rz) / surface_tiling;
		float d = texture(surface_detail, uvx).r * w.x + texture(surface_detail, uvy).r * w.y + texture(surface_detail, uvz).r * w.z;
		base.rgb *= mix(1.0, d, detail_strength);
		float r = texture(surface_roughness, uvx).r * w.x + texture(surface_roughness, uvy).r * w.y + texture(surface_roughness, uvz).r * w.z;
		rough = clamp(mix(roughness, r, roughness_strength), 0.0, 1.0);
		// Whiteout triplanar normal blend (no tangents), in rest space.
		vec3 tx = unpack_normal(texture(surface_normal, uvx), normal_strength);
		vec3 ty = unpack_normal(texture(surface_normal, uvy), normal_strength);
		vec3 tz = unpack_normal(texture(surface_normal, uvz), normal_strength);
		// Tangent-space slopes turn back with the projection.
		tx.xy = rx * tx.xy;
		ty.xy = ry * ty.xy;
		tz.xy = rz * tz.xy;
		tx = vec3(tx.xy + rest_n.zy, abs(tx.z) * rest_n.x);
		ty = vec3(ty.xy + rest_n.xz, abs(ty.z) * rest_n.y);
		tz = vec3(tz.xy + rest_n.xy, abs(tz.z) * rest_n.z);
		vec3 n = normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
		NORMAL = normalize((mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * n)));
	}
	ALBEDO = base.rgb;
	ROUGHNESS = rough;
	METALLIC = metallic;
	SPECULAR = specular;
	if (emissive) {
		EMISSION = emission.rgb * emission_energy;
	}
	// Ambient is the preset's, absorbed like the sun, and so gone at depth.
	EMISSION += ALBEDO * world_ambient * absorb(depth_m) * (1.0 - METALLIC);
	// ALPHA_HOOK
}

void light() {
	// Only the sun's path crosses the water (#875): spot and omni lights are near the fragment and are not absorbed.
	vec3 path = LIGHT_IS_DIRECTIONAL ? absorb(depth_m) : vec3(1.0);
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * path * ATTENUATION * ndl / PI * (1.0 - METALLIC);
	vec3 h = normalize(LIGHT + VIEW);
	float shininess = pow(2.0, (1.0 - ROUGHNESS) * 9.0 + 1.0);
	SPECULAR_LIGHT += LIGHT_COLOR * path * ATTENUATION * SPECULAR_AMOUNT * ndl
		* pow(max(dot(NORMAL, h), 0.0), shininess) * (shininess + 8.0) / (8.0 * PI);
}
