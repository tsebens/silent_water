// Shared by the wear shaders: surfaces laid on in model space, so every part has the same grain size whatever its UVs.

// The two planes that face the surface most squarely, and their weights (after Inigo Quilez's biplanar mapping).
void biplanar_axes(vec3 n, out ivec3 major, out ivec3 median, out vec2 weight) {
	n = abs(n);
	major = (n.x > n.y && n.x > n.z) ? ivec3(0, 1, 2) : (n.y > n.z) ? ivec3(1, 2, 0) : ivec3(2, 0, 1);
	ivec3 minor = (n.x < n.y && n.x < n.z) ? ivec3(0, 1, 2) : (n.y < n.z) ? ivec3(1, 2, 0) : ivec3(2, 0, 1);
	median = ivec3(3) - minor - major;
	weight = clamp((vec2(n[major.x], n[median.x]) - 0.5773) / (1.0 - 0.5773), 0.0, 1.0);
	weight = weight * weight;
	weight /= max(weight.x + weight.y, 1e-4);
}
