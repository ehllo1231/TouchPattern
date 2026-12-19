shader_type canvas_item;
render_mode unshaded;

// The control extends this far past the hit area so the thin rim can bloom outside.
uniform float margin = 8.0;
uniform vec2 bar_size = vec2(320.0, 48.0);
uniform float focus_amount : hint_range(0.0, 1.0) = 0.0;
uniform bool playable = true;
uniform bool locked = false;
uniform vec4 accent_color : source_color;

// Coverage of a stroke thinner than a screen pixel changes smoothly as a row scrolls.
float hairline(float distance_to_line, float width, float pixel) {
	return clamp((0.5 * (width + pixel) - distance_to_line) / pixel, 0.0, min(1.0, width / pixel));
}

void fragment() {
	vec2 p = UV * (bar_size + 2.0 * margin) - margin;
	float x = clamp(p.x / bar_size.x, 0.0, 1.0);
	float h = bar_size.y;
	float y = clamp(p.y / h, 0.0, 1.0);
	vec3 accent = accent_color.rgb;

	// Each open rule bends inward briefly on the left and dissolves before it meets the other.
	float left_bevel = h * 0.17;
	float rail_ends = smoothstep(0.0, left_bevel * 1.4, p.x) * (1.0 - smoothstep(0.12, 0.95, x));
	float vertical_inset = min(p.y, h - p.y);
	float rule_edge = max(-vertical_inset, (left_bevel - p.x - vertical_inset) * 0.7071);
	float rail = hairline(abs(rule_edge), 0.63, max(fwidth(rule_edge), 0.0001)) * rail_ends * 0.39;
	float wash = (1.0 - smoothstep(-0.5, 0.5, max(-p.y, p.y - h))) * rail_ends * 0.045;
	vec4 idle = vec4(vec3(0.043, 0.054, 0.086) * wash, wash);
	idle = mix(idle, vec4(0.68, 0.70, 0.77, 1.0), rail);

	// Keep the tip clear of the chart diamond without changing either hit area.
	float tip = bar_size.x - 4.0;
	float edge = max(max(-p.y, p.y - h), -p.x);
	edge = max(edge, (h * 0.33 - p.x - p.y) * 0.7071);
	edge = max(edge, (p.x - tip + abs(p.y - h * 0.5) * 0.90) * 0.7433);
	float pixel = max(fwidth(edge), 0.0001);
	float inside = 1.0 - smoothstep(-0.5 * pixel, 0.5 * pixel, edge);

	// Broad light enters near the star, then catches the lower lip close to the arrow.
	float star_light = exp(-8.0 * x);
	float lip_light = exp(-20.0 * (x - 0.73) * (x - 0.73));
	float breath = 0.92 + 0.08 * sin(TIME * 2.25);
	float lower_lip = exp(-max(h - p.y, 0.0) / (h * 0.20));
	float upper_lip = exp(-max(p.y, 0.0) / (h * 0.11));
	float light = 0.075 + 0.36 * star_light + 0.06 * lip_light;
	light += (0.14 + 0.32 * lip_light) * lower_lip + (0.05 + 0.09 * lip_light) * upper_lip;
	float glass_alpha = inside * (0.70 + 0.16 * lower_lip);
	vec3 glass = mix(vec3(0.043, 0.057, 0.085), accent, light * breath);

	float rim_energy = (0.68 + 0.17 * y + 0.17 * star_light + 0.16 * y * lip_light)
			* (1.0 - 0.85 * smoothstep(0.78 + 0.08 * y, 1.0, x));
	float halo = exp(-max(edge, 0.0) * 0.55) * (0.022 + 0.14 * star_light + 0.10 * y * lip_light)
			* rim_energy * breath;
	vec4 selected = vec4(accent * halo, halo);
	selected = mix(selected, vec4(glass, 1.0), glass_alpha);
	float rim = hairline(abs(edge), 0.96, pixel) * min(rim_energy, 1.0);
	vec3 rim_color = mix(accent, vec3(1.0), 0.35 + 0.38 * (1.0 - x) + 0.12 * y);
	selected = mix(selected, vec4(rim_color, 1.0), rim);

	vec2 glyph = p - vec2(tip - 26.0, h * 0.5);
	float arrow = max(-glyph.x - 3.7, (abs(glyph.y) * 1.35 + glyph.x - 4.2) * 0.595);
	float arrow_alpha = (1.0 - smoothstep(-pixel * 0.5, pixel * 0.5, arrow)) * float(playable && !locked);
	selected = mix(selected, vec4(mix(accent, vec3(1.0), 0.18), 1.0), arrow_alpha);

	vec4 surface = mix(idle, selected, focus_amount);
	if (locked) {
		// Use the arrow's reserved space, even while an off-center song is turning.
		vec2 g = glyph / mix(0.90, 1.08, focus_amount);
		float shackle = abs(length(vec2(g.x, min(g.y + 3.4, 0.0))) - 4.0) - 0.95;
		shackle = max(shackle, g.y + 1.0);
		vec2 block = abs(g - vec2(0.0, 3.1)) - vec2(4.9, 3.2);
		float body = length(max(block, 0.0)) + min(max(block.x, block.y), 0.0) - 1.5;
		float pin = length(g - vec2(0.0, clamp(g.y, 2.3, 4.2))) - 1.15;
		float edge_lock = min(shackle, max(body, -pin));
		float alpha = 1.0 - smoothstep(-pixel * 0.65, pixel * 0.65, edge_lock);
		vec3 ink = mix(vec3(0.88, 0.84, 1.0), vec3(1.0), focus_amount);
		surface = mix(surface, vec4(ink, 1.0), alpha * mix(0.86, 1.0, focus_amount));
	}
	COLOR *= vec4(surface.rgb / max(surface.a, 0.0001), surface.a);
}
