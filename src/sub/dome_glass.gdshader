shader_type spatial;
// The pilot's dome glass: a clear, faintly tinted, glossy pane (what the StandardMaterial3D it replaces drew). It is drawn
// after the water pass, so it attenuates itself over the water between the eye and the glass, the same way the ocean
// surface and marine snow do (water_light.gdshaderinc). From inside the hull that is nearly nothing.
render_mode blend_mix, cull_disabled, shadows_disabled, specular_schlick_ggx;

#include "res://src/world/water_light.gdshaderinc"

uniform vec4 glass_color : source_color = vec4(0.6, 0.8, 0.9, 0.07);
uniform float roughness : hint_range(0.0, 1.0) = 0.04;
uniform float metallic : hint_range(0.0, 1.0) = 0.2;
// Hull volume in render space (the interior is still); the water on the line of sight excludes it.
uniform vec3 hull_center = vec3(0.0);
uniform vec3 hull_half_extents = vec3(2.0, 2.0, 5.0);

varying vec3 glass_r;

void vertex() {
	glass_r = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 cam_r = INV_VIEW_MATRIX[3].xyz;
	ALBEDO = glass_color.rgb * view_transmit(cam_r, glass_r, hull_center, hull_half_extents);
	ALPHA = glass_color.a;
	ROUGHNESS = roughness;
	METALLIC = metallic;
}
