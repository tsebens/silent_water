shader_type spatial;
// A textured interior role's surface (docs/palette.md, "Textured roles"). Colour is the role's swatch alone; the
// greyscale detail map only scales it. Detail, normal and roughness maps are projected triplanar in world space with
// one scale per role, and blend toward the worn variant by the wear at the point: the weight baked into the mesh's
// COLOR_0 where present (tools/build_sub_hull.py: weight in red, alpha 0 marks it as baked; an unbaked mesh reads
// COLOR as opaque white), scaled by `wear_gain`, and the role's uniform `wear` where absent. A shader-side edge term
// (path B of #1686) raises it on creases of meshes that carry smooth normals. Worn is smoother and shinier, never
// dirty: the worn maps carry no stain, and the wear never changes the swatch.
// The OPACITY_HOOK marker is filled in by TexturedRoleMaterial for a role below full opacity.
render_mode specular_schlick_ggx;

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

void fragment() {
	vec3 n0 = normalize(world_n);
	vec3 w = pow(abs(n0), vec3(4.0));
	w /= (w.x + w.y + w.z + 1e-5);
	vec2 uvx = world_pos.zy / grain_scale;
	vec2 uvy = world_pos.xz / grain_scale;
	vec2 uvz = world_pos.xy / grain_scale;

	// Baked weight where the mesh carries one, else the role's uniform wear; creases add on top.
	float wear_here = baked.a < 0.5 ? clamp(baked.r * wear_gain, 0.0, 1.0) : wear;
	wear_here = max(wear_here, clamp(length(fwidth(n0)) * 8.0, 0.0, 1.0) * edge_wear);

	float d = mix(texture(detail_map, uvx).r * w.x + texture(detail_map, uvy).r * w.y + texture(detail_map, uvz).r * w.z,
		texture(worn_detail_map, uvx).r * w.x + texture(worn_detail_map, uvy).r * w.y + texture(worn_detail_map, uvz).r * w.z, wear_here);
	float r = mix(texture(roughness_map, uvx).r * w.x + texture(roughness_map, uvy).r * w.y + texture(roughness_map, uvz).r * w.z,
		texture(worn_roughness_map, uvx).r * w.x + texture(worn_roughness_map, uvy).r * w.y + texture(worn_roughness_map, uvz).r * w.z, wear_here);
	vec3 nx = mix(texture(normal_map, uvx), texture(worn_normal_map, uvx), wear_here).xyz;
	vec3 ny = mix(texture(normal_map, uvy), texture(worn_normal_map, uvy), wear_here).xyz;
	vec3 nz = mix(texture(normal_map, uvz), texture(worn_normal_map, uvz), wear_here).xyz;

	// Whiteout triplanar normal blend (no tangents), in world space.
	vec3 tx = unpack_normal(nx, normal_strength);
	vec3 ty = unpack_normal(ny, normal_strength);
	vec3 tz = unpack_normal(nz, normal_strength);
	tx = vec3(tx.xy + n0.zy, abs(tx.z) * n0.x);
	ty = vec3(ty.xy + n0.xz, abs(ty.z) * n0.y);
	tz = vec3(tz.xy + n0.xy, abs(tz.z) * n0.z);
	vec3 n = normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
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
