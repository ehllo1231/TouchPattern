// Projected positions of the ionizing sources, in portrait-width units.
const vec2 VIOLET_CORE = vec2(0.183, 0.239);
const vec2 VIOLET_COMPANION = vec2(0.243, 0.207);
const vec2 CYAN_CORE = vec2(0.911, 0.310);
const vec2 CYAN_COMPANION = vec2(0.856, 1.145);

// The bake and the live compositor share radiometric units and spectra.
const vec4 COLUMN_RANGE = vec4(24.0, 6.0, 9.0, 24.0);

vec4 decode_column(vec4 encoded) {
	vec4 square = encoded * encoded;
	return square * square * COLUMN_RANGE;
}

float spectral_side(vec2 uv) {
	float divide = 0.49 + 0.20 * (1.0 - smoothstep(0.015, 0.21, uv.y));
	return smoothstep(divide - 0.10, divide + 0.10, uv.x);
}

vec3 emitted_light(vec4 column, float side) {
	float line = column.x;
	float continuum = column.y;
	float excited = smoothstep(0.12, 0.88, column.w / max(line, 0.00001));
	float dense = smoothstep(0.03, 0.88, continuum);
	vec3 reflected = mix(mix(vec3(0.020, 0.004, 0.11), vec3(0.104, 0.030, 0.38), dense),
			mix(vec3(0.003, 0.016, 0.091), vec3(0.014, 0.14, 0.41), dense), side);
	vec3 cool = mix(vec3(0.20, 0.065, 0.94), vec3(0.010, 0.34, 0.98), side);
	vec3 warm = mix(vec3(0.98, 0.047, 0.70), vec3(0.005, 0.98, 0.82), side);
	vec3 faint = mix(mix(vec3(0.080, 0.020, 0.42), vec3(0.32, 0.016, 0.36), excited),
			mix(vec3(0.002, 0.090, 0.34), vec3(0.002, 0.24, 0.31), excited), side);
	vec3 line_color = mix(faint, mix(cool, warm, 0.84 * excited), smoothstep(0.025, 0.85, line));
	vec3 core = mix(mix(vec3(0.80, 0.70, 1.10), vec3(1.12, 0.79, 1.03), excited),
			mix(vec3(0.66, 0.82, 1.13), vec3(0.68, 1.07, 1.12), excited), side);
	line_color = mix(line_color, core, smoothstep(0.95, 5.4, line));
	float hot_flux = 2.1 * line * smoothstep(1.25, 4.3, line);
	return (line + hot_flux) * line_color + continuum * reflected;
}

float peak_flux(vec3 v) {
	return max(v.r, max(v.g, v.b));
}
