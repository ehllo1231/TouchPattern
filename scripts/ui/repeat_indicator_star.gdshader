shader_type canvas_item;
render_mode unshaded;

void fragment() {
	// One quad spans 20% of the tile. The luminous disc spans a quarter of it.
	float radius = length(UV - vec2(0.5)) * 2.0;
	float edge = max(fwidth(radius) * 0.5, 0.012);
	float disc = 1.0 - smoothstep(0.25 - edge, 0.25 + edge, radius);
	float halo = 0.48 * exp(-5.5 * radius * radius) * (1.0 - smoothstep(0.80, 1.0, radius));
	float alpha = disc + (1.0 - disc) * halo;
	float center = (1.0 - smoothstep(0.08, 0.28, radius)) * disc;
	vec3 light = mix(COLOR.rgb, vec3(0.96), 0.72 * center);
	COLOR = vec4(light, COLOR.a * alpha);
}
