shader_type sky;
// Daytime sky: a blue dome fading to a haze at the horizon, and a sun disc with a glow.
// Every colour is a uniform set by SurfaceLighting from the active LightPreset (palette swatches).

uniform vec3 sky_color : source_color = vec3(0.0);
uniform vec3 haze_color : source_color = vec3(0.0);
uniform vec3 sun_color : source_color = vec3(0.0);
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);
// Angular radius of the disc in radians; 0 draws no disc (and no glow).
uniform float sun_disc_size = 0.0;
uniform float sun_glow = 0.0;
uniform float haze_height = 0.25;

// Cloud layer: a flat plane of two-octave value noise, drifting along the wind. No raymarching.
// Cloud shades derive from sky_color / sun_color; the side away from the sun is darker.
// 0 cover draws no clouds.
uniform float cloud_amount = 0.0;
// Horizontal drift direction (unit, xz) and speed in noise units per second.
uniform vec2 wind_direction = vec2(1.0, 0.0);
uniform float cloud_speed = 0.004;
uniform float cloud_scale = 1.6;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = max(dir.y, 0.0);
	float haze = 1.0 - smoothstep(0.0, haze_height, up);
	vec3 col = mix(sky_color, haze_color, haze * haze);
	// Below the horizon: the haze, so nothing shows a seam.
	if (dir.y < 0.0) {
		col = haze_color;
	}
	if (sun_disc_size > 0.0) {
		float c = clamp(dot(dir, normalize(sun_direction)), -1.0, 1.0);
		float ang = acos(c);
		float disc = 1.0 - smoothstep(sun_disc_size * 0.9, sun_disc_size, ang);
		float glow = exp(-ang * ang / (sun_disc_size * sun_disc_size * 60.0)) * sun_glow;
		col += sun_color * glow;
		col = mix(col, sun_color * 4.0, disc);
	}
	if (cloud_amount > 0.0 && dir.y > 0.0) {
		vec2 uv = dir.xz / (dir.y + 0.15) * cloud_scale + wind_direction * TIME * cloud_speed;
		float n = value_noise(uv) * 0.65 + value_noise(uv * 2.3 + 17.0) * 0.35;
		float cover = smoothstep(1.0 - cloud_amount, 1.0 - cloud_amount + 0.25, n);
		// Fade toward the horizon, where the plane's noise bunches up.
		cover *= smoothstep(0.0, 0.2, dir.y);
		vec3 sun_dir = normalize(sun_direction);
		float toward = dot(normalize(dir.xz + vec2(0.0001)), normalize(sun_dir.xz + vec2(0.0001)));
		vec3 lit = mix(sky_color, sun_color, 0.85);
		vec3 shade = mix(lit, sky_color * 0.55, 0.6 * (0.5 - 0.5 * toward));
		col = mix(col, shade, cover * 0.9);
	}
	COLOR = col;
}
