shader_type canvas_item;
render_mode unshaded;

uniform vec2 rect_size;

void fragment() {
	vec2 p = (UV - 0.5) * rect_size;
	p.y += 0.35;
	float x = abs(p.x);
	vec2 light = vec2(x - 87.0, p.y);
	vec3 accent = p.x < 0.0 ? vec3(0.73, 0.36, 1.0) : vec3(0.36, 0.76, 1.0);
	float halo = 0.45 * exp(-dot(light, light) / 21.0);
	float diamond_edge = abs(light.x) + abs(light.y) - 2.8;
	float diamond = clamp(0.5 - diamond_edge / max(fwidth(diamond_edge), 0.001), 0.0, 1.0);

	// Leave a gap at the bright end of each rule, then fade it toward the edge.
	float pixel = fwidth(p.y);
	float half_stroke = 0.5 * max(0.8, pixel);
	float stroke = clamp((half_stroke + pixel * 0.5 - abs(p.y)) / pixel, 0.0, 1.0);
	float rule = stroke * smoothstep(98.0, 99.0, x) * (1.0 - smoothstep(99.0, 171.0, x));
	float ink = max(diamond, rule * 0.85);
	vec3 color = mix(accent, vec3(1.0), 0.96 * ink);
	COLOR = vec4(color, COLOR.a * (ink + halo * (1.0 - ink)));
}
