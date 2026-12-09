shader_type canvas_item;
render_mode unshaded;

// The control extends this far past the hit area so the thin rim can bloom outside.
uniform float margin = 8.0;
uniform vec2 bar_size = vec2(320.0, 48.0);
uniform float focus_amount : hint_range(0.0, 1.0) = 0.0;
uniform bool playable = true;
uniform sampler2D accent_strip : source_color, filter_linear, repeat_disable;

void fragment() {
	vec2 p = UV * (bar_size + 2.0 * margin) - margin;
	float x = clamp(p.x / bar_size.x, 0.0, 1.0);
	float h = bar_size.y;
	// Leave visible air before the chart diamond while the two hit areas stay adjacent.
	float tip = bar_size.x - 4.0;
	float edge = max(max(-p.y, p.y - h), -p.x);
	edge = max(edge, (h * 0.33 - p.x - p.y) * 0.7071);
	edge = max(edge, (p.y - h - p.x + h * 0.30 * (1.0 - focus_amount)) * 0.7071);
	edge = max(edge, (p.x - tip + abs(p.y - h * 0.5) * 0.90) * 0.7433);
	float pixel = max(fwidth(edge), 0.65);
	float inside = 1.0 - smoothstep(-0.5 * pixel, 0.5 * pixel, edge);
	vec3 accent = texture(accent_strip, vec2(mix(0.20, 1.0, x), 0.5)).rgb;

	// The light stays in motion when a new hue passes through it.
	float breath = 0.5 + 0.5 * sin(TIME * 2.25);
	float inner_rim = exp(-abs(edge) * 0.16) * (0.13 + 0.06 * breath);
	float ends = 0.08 * pow(abs(2.0 * x - 1.0), 2.0);
	vec3 glass = mix(vec3(0.041, 0.052, 0.076), accent,
			focus_amount * (0.065 + ends + inner_rim));
	float alpha = inside * mix(0.38, 0.85, focus_amount);
	vec3 ink = glass * alpha;

	float halo = focus_amount * exp(-abs(edge) * 0.42) * (0.15 + 0.08 * breath) * (1.0 - alpha);
	ink += accent * halo;
	alpha += halo;
	vec3 rim = mix(vec3(0.65, 0.67, 0.73), mix(accent, vec3(1.0), 0.33 * (1.0 - x)), focus_amount);
	float line = 1.0 - smoothstep(0.0, pixel * 0.5 + 0.55, abs(edge));
	float rim_alpha = line * mix(mix(0.43, 0.08, x), mix(1.0, 0.78, x), focus_amount);
	ink = mix(ink, rim, rim_alpha);
	alpha = mix(alpha, 1.0, rim_alpha);

	vec2 glyph = p - vec2(tip - 26.0, h * 0.5);
	float arrow = max(-glyph.x - 3.7, (abs(glyph.y) * 1.35 + glyph.x - 4.2) * 0.595);
	float arrow_alpha = (1.0 - smoothstep(-pixel * 0.5, pixel * 0.5, arrow)) * focus_amount * float(playable);
	ink = mix(ink, mix(accent, vec3(1.0), 0.18), arrow_alpha);
	alpha = mix(alpha, 1.0, arrow_alpha);
	COLOR *= vec4(ink / max(alpha, 0.0001), alpha);
}
