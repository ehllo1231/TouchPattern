vec4 snow_color(float radial_distance, float brightness) {
	float radius = radial_distance;
	float aa = max(fwidth(radius), 0.02);
	float core = 1.0 - smoothstep(0.85 - aa * 0.5, 0.85 + aa * 0.5, radius);
	float halo = 1.0 - smoothstep(0.85, 1.25, radius);
	return vec4(0.94, 0.96, 1.0, brightness * max(core, halo * 0.16));
}
