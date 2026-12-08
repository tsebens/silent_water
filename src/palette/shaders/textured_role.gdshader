shader_type spatial;
// A textured interior role's surface (docs/palette.md, "Textured roles"). Colour is the role's swatch alone; the
// greyscale detail map only scales it. Detail, normal and roughness maps are projected triplanar in world space with
// one scale per role, and blend toward the worn variant by the wear at the point: the weight baked into the mesh's
// COLOR_0 where present (tools/build_sub_hull.py: weight in red, alpha 0 marks it as baked; an unbaked mesh reads
// COLOR as opaque white), scaled by `wear_gain`, and the role's uniform `wear` where absent. A shader-side edge term
// (path B of #1686) raises it on creases of meshes that carry smooth normals. Worn is smoother and shinier, never
// dirty: the worn maps carry no stain, and the wear never changes the swatch.
// The OPACITY_HOOK marker is filled in by TexturedRoleMaterial for a role below full opacity, and the DEFINE_HOOK
// marker with the WEAR_BLEND define for a role whose wear varies on the surface (baked weight or crease term). Without
// it (uniform wear) one map set is sampled and the worn maps are never read (docs/palette.md, "Cost").
render_mode specular_schlick_ggx;

// DEFINE_HOOK

uniform vec4 albedo : source_color; // the role's swatch, set by TexturedRoleMaterial
uniform float opacity = 1.0;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.5;
uniform bool emissive = false;
uniform vec4 emission : source_color; // the role's glow swatch
uniform float emission_energy = 1.0;

uniform sampler2D detail_map : repeat_enable, filter_linear_mipmap;
uniform sampler2D normal_map : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D roughness_map : repeat_enable, filter_linear_mipmap;
uniform sampler2D worn_detail_map : repeat_enable, filter_linear_mipmap;
uniform sampler2D worn_normal_map : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D worn_roughness_map : repeat_enable, filter_linear_mipmap;
uniform float grain_scale = 1.0; // metres per texture repeat
uniform float wear : hint_range(0.0, 1.0) = 0.0; // the uniform wear, for a mesh without a baked weight
uniform float wear_gain : hint_range(0.0, 1.0) = 1.0; // scales a baked weight: hull walls least, control frames most
uniform float edge_wear : hint_range(0.0, 1.0) = 0.0; // wear the edge term adds on a crease (smooth-normal meshes)
uniform float detail_strength : hint_range(0.0, 1.0) = 1.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float roughness_strength : hint_range(0.0, 1.0) = 1.0;

varying vec3 world_pos;
varying vec3 world_n;
varying vec4 baked;

void vertex() {
	baked = COLOR;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_n = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

// A tangent-space normal sample, its slope scaled by `strength`.
vec3 unpack_normal(vec3 tex, float strength) {
	return (tex * 2.0 - 1.0) * vec3(strength, strength, 1.0);
}

// The whiteout contribution of one projection plane (0: x, 1: y, 2: z), tangent normal `t`, as a world normal.
vec3 plane_normal(int axis, vec3 t, vec3 n0) {
	if (axis == 0) {
		return vec3(abs(t.z) * n0.x, t.y + n0.y, t.x + n0.z);
	} else if (axis == 1) {
		return vec3(t.x + n0.x, abs(t.z) * n0.y, t.y + n0.z);
	}
	return vec3(t.x + n0.x, t.y + n0.y, abs(t.z) * n0.z);
}

vec2 plane_uv(int axis) {
	vec2 p = axis == 0 ? world_pos.zy : (axis == 1 ? world_pos.xz : world_pos.xy);
	return p / grain_scale;
}

void fragment() {
	vec3 n0 = normalize(world_n);
	// Only the two strongest projection planes are sampled (the third carries the least weight); weights renormalised.
	vec3 w = pow(abs(n0), vec3(4.0));
	int skip = (w.x <= w.y && w.x <= w.z) ? 0 : ((w.y <= w.z) ? 1 : 2);
	int ia = skip == 0 ? 1 : 0;
	int ib = skip == 2 ? 1 : 2;
	float wa = w[ia];
	float wb = w[ib];
	float wsum = wa + wb + 1e-5;
	wa /= wsum;
	wb /= wsum;
	vec2 uva = plane_uv(ia);
	vec2 uvb = plane_uv(ib);

#ifdef WEAR_BLEND
	// Baked weight where the mesh carries one, else the role's uniform wear; creases add on top.
	float wear_here = baked.a < 0.5 ? clamp(baked.r * wear_gain, 0.0, 1.0) : wear;
	wear_here = max(wear_here, clamp(length(fwidth(n0)) * 8.0, 0.0, 1.0) * edge_wear);
	float d = mix(texture(detail_map, uva).r * wa + texture(detail_map, uvb).r * wb,
		texture(worn_detail_map, uva).r * wa + texture(worn_detail_map, uvb).r * wb, wear_here);
	float r = mix(texture(roughness_map, uva).r * wa + texture(roughness_map, uvb).r * wb,
		texture(worn_roughness_map, uva).r * wa + texture(worn_roughness_map, uvb).r * wb, wear_here);
	vec3 na = mix(texture(normal_map, uva), texture(worn_normal_map, uva), wear_here).xyz;
	vec3 nb = mix(texture(normal_map, uvb), texture(worn_normal_map, uvb), wear_here).xyz;
#else
	// Uniform wear: the material binds the one map set the role's wear is nearest, and the worn set is never read.
	float d = texture(detail_map, uva).r * wa + texture(detail_map, uvb).r * wb;
	float r = texture(roughness_map, uva).r * wa + texture(roughness_map, uvb).r * wb;
	vec3 na = texture(normal_map, uva).xyz;
	vec3 nb = texture(normal_map, uvb).xyz;
#endif

	// Whiteout triplanar normal blend (no tangents), in world space.
	vec3 n = normalize(plane_normal(ia, unpack_normal(na, normal_strength), n0) * wa
		+ plane_normal(ib, unpack_normal(nb, normal_strength), n0) * wb);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	ALBEDO = albedo.rgb * mix(1.0, d, detail_strength);
	ROUGHNESS = clamp(mix(roughness, r, roughness_strength), 0.0, 1.0);
	METALLIC = metallic;
	SPECULAR = specular;
	if (emissive) {
		EMISSION = emission.rgb * emission_energy;
	}
	// OPACITY_HOOK
}
