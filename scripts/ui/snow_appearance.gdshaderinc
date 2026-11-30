vec4 snow_color(float radial_distance, float brightness) {
	float radius = radial_distance;
	float aa = max(fwidth(radius), 0.02);
	float core = 1.0 - smoothstep(0.85 - aa * 0.5, 0.85 + aa * 0.5, radius);
	float halo = 1.0 - smoothstep(0.85, 1.25, radius);
	// Above the original preset maximum, the snow lightens to a cool white.
	vec3 tint = mix(vec3(0.255, 0.24, 0.35), vec3(0.94, 0.96, 1.0), smoothstep(0.83, 1.0, brightness));
	return vec4(tint, brightness * max(core, halo * 0.16));
}
