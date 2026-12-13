shader_type canvas_item;
render_mode unshaded, blend_add;

uniform float reveal : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	// Mirror the two tapered rays around the lettering. Distances are in design pixels.
	vec2 p = abs(UV - 0.5) * vec2(368.0, 36.0);
	float x = p.x - 136.0;
	float taper = 1.0 - smoothstep(0.0, 44.0, x);
	float aa = max(fwidth(p.y), 0.55);
	float bar = smoothstep(-0.6, 0.6, x) * taper;
	float core = 1.0 - smoothstep(0.95 - aa * 0.5, 0.95 + aa * 0.5, p.y);
	float glow = exp(-p.y * p.y / 23.0) * smoothstep(-11.0, 6.0, x) * taper;
	// One glint travels outwards on entry, leaving a steady soft line.
	float distance_to_glint = (x - reveal * 64.0) / 10.0;
	float glint = exp(-distance_to_glint * distance_to_glint) * (1.0 - reveal);
	vec3 ink = mix(COLOR.rgb, vec3(1.0), 0.55);
	float aura = exp(-p.y * p.y / 155.0) * (1.0 - smoothstep(90.0, 133.0, p.x));
	vec3 light = ink * core * bar + COLOR.rgb * (0.10 * aura + glow * (0.20 + 0.65 * glint));
	COLOR = vec4(light, COLOR.a);
}
