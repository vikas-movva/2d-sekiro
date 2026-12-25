shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled;

uniform float opacity : hint_range(0.0, 1.0) = 0.8;

// Strands run along the cut. Separate the dry edge into fine hairs while
// keeping the wet center readable at the fixed gameplay camera distance.
float grain(float x) {
	return fract(sin(x * 17.279 + 8.17) * 893.43);
}

float fibers(float x) {
	float i = floor(x);
	return mix(grain(i), grain(i + 1.0), smoothstep(0.0, 1.0, fract(x)));
}

void fragment() {
	float age = UV.x;
	float along = UV2.x;
	float pressure = (1.0 - smoothstep(0.06, 1.0, age)) * smoothstep(0.0, 1.8, along);
	// Once the brush lifts, taper the last samples to a point.
	pressure *= smoothstep(0.0, 1.6, UV2.y);
	float width = 0.16 + 0.84 * pressure;
	float v = (UV.y - 0.14) / width + 0.14;
	v += 0.018 * sin(along * 1.4 + v * 4.0) + 0.012 * (fibers(along * 3.3) - 0.5);
	float clumps = fibers(v * 16.0 + 0.12 * along);
	float fine = fibers(v * 58.0 + 0.24 * along);
	float ink = 0.54 * clumps + 0.46 * fine;
	float rim = smoothstep(0.0, 0.06, v) * (1.0 - smoothstep(0.12, 0.36, v));
	float wash = smoothstep(0.09, 0.25, v) * (1.0 - smoothstep(0.32, 0.97, v));
	float marks = smoothstep(0.23, 0.67, ink + pressure * 0.18 - v * 0.21);
	float paint = rim * (0.6 + 0.4 * fine) + wash * (0.13 + 0.83 * marks);
	ALBEDO = vec3(1.0);
	ALPHA = opacity * min(1.0, paint) * sqrt(pressure);
}
