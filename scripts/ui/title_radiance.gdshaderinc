// Projected positions of the ionizing sources, in portrait-width units.
const vec2 VIOLET_CORE = vec2(0.183, 0.239);
const vec2 VIOLET_COMPANION = vec2(0.243, 0.207);
const vec2 CYAN_CORE = vec2(0.911, 0.310);
const vec2 CYAN_COMPANION = vec2(0.856, 1.145);

// The bake and the live compositor share radiometric units and spectra.
vec3 decode_column(vec3 encoded) {
	vec3 square = encoded * encoded;
	return square * square * vec3(24.0, 6.0, 9.0);
}

float spectral_side(vec2 uv) {
	float divide = 0.49 + 0.20 * (1.0 - smoothstep(0.015, 0.21, uv.y));
	return smoothstep(divide - 0.10, divide + 0.10, uv.x);
}

vec3 emitted_light(vec3 column, float side) {
	float line = column.x;
	float continuum = column.y;
	vec3 dark = mix(vec3(0.022, 0.002, 0.10), vec3(0.0013, 0.029, 0.070), side);
	vec3 gas = mix(vec3(0.15, 0.011, 0.36), vec3(0.002, 0.18, 0.27), side);
	vec3 ion = mix(vec3(0.82, 0.044, 1.18), vec3(0.006, 0.92, 1.01), side);
	vec3 hot = mix(vec3(1.05, 0.78, 1.16), vec3(0.53, 1.12, 1.14), side);
	vec3 continuum_color = mix(dark, gas, smoothstep(0.015, 0.65, continuum));
	vec3 faint = mix(vec3(0.22, 0.022, 0.58), vec3(0.003, 0.21, 0.48), side);
	vec3 line_color = mix(mix(faint, ion, smoothstep(0.08, 0.96, line)), hot, smoothstep(1.4, 5.8, line));
	// Reserve the extra HDR range for the most strongly irradiated parcels.
	float hot_flux = 2.1 * line * smoothstep(1.25, 4.3, line);
	return (line + hot_flux) * line_color + continuum * continuum_color;
}

float peak_flux(vec3 v) {
	return max(v.r, max(v.g, v.b));
}
