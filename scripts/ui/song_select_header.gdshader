shader_type canvas_item;
render_mode unshaded;

uniform vec2 rect_size;
uniform bool fade_right_only = false;
uniform float stroke_scale = 1.0;
uniform float text_scale = 1.0;

void fragment() {
	vec2 p = (UV - 0.5) * rect_size;
	p.y += 0.35;
	float pixel = fwidth(p.y);
	float half_stroke = 0.5 * max(0.8, pixel) * stroke_scale;
	float stroke = clamp((half_stroke + pixel * 0.5 - abs(p.y)) / pixel, 0.0, 1.0);
	if (fade_right_only) {
		COLOR.a *= stroke * (1.0 - smoothstep(0.5, 1.0, UV.x));
	} else {
		float x = abs(p.x);
		// RINNER spans 112 design units. Follow its edges as the text grows.
		float diamond_x = 87.0 + 56.0 * (text_scale - 1.0);
		vec2 light = vec2(x - diamond_x, p.y);
		float halo = 0.45 * exp(-dot(light, light) / 21.0);
		float diamond_edge = abs(light.x) + abs(light.y) - 2.8;
		float diamond = clamp(0.5 - diamond_edge / max(fwidth(diamond_edge), 0.001), 0.0, 1.0);

		// Leave a gap at the bright end of each rule, then fade it toward the edge.
		float fade = smoothstep(11.0, 12.0, light.x) * (1.0 - smoothstep(diamond_x + 12.0, 171.0, x));
		float ink = max(diamond, stroke * fade * 0.85);
		vec3 color = mix(COLOR.rgb, vec3(1.0), 0.35 * diamond);
		// Shadow only the diamonds and rules, leaving the cover visible between them.
		float dy = abs(p.y - 0.7);
		float diamond_shadow = 0.38 * (1.0 - smoothstep(2.4, 6.0, abs(light.x) + dy));
		float rule_shadow = 0.24 * fade * (1.0 - smoothstep(0.0, 1.9, dy));
		float shade = max(diamond_shadow, rule_shadow);
		float light_alpha = ink + halo * (1.0 - ink);
		float alpha = mix(shade, 1.0, light_alpha);
		vec3 shaded = mix(vec3(0.05, 0.066, 0.094), color, light_alpha / max(alpha, 0.0001));
		COLOR = vec4(shaded, COLOR.a * alpha);
	}
}
