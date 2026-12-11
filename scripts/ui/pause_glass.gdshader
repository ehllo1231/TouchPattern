shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform vec2 panel_size = vec2(394.0, 610.0);
uniform float shadow_margin = 32.0;
uniform float corner_radius : hint_range(0.0, 40.0) = 4.0;
uniform vec4 top_ink : source_color = vec4(0.077, 0.092, 0.153, 1.0);
uniform vec4 bottom_ink : source_color = vec4(0.052, 0.065, 0.111, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.966;
uniform float shadow_strength : hint_range(0.0, 1.0) = 0.28;

float panel_distance(vec2 pos) {
	vec2 d = abs(pos) - 0.5 * panel_size + corner_radius;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - corner_radius;
}

void fragment() {
	vec2 p = (UV - 0.5) * (panel_size + 2.0 * shadow_margin);
	float edge = panel_distance(p);
	float aa = max(fwidth(edge), 0.01);
	float fill = opacity * (1.0 - smoothstep(-0.5 * aa, 0.5 * aa, edge));
	float height = clamp(p.y / panel_size.y + 0.5, 0.0, 1.0);
	vec3 ink = mix(top_ink.rgb, bottom_ink.rgb, height);
	float shadow_edge = max(panel_distance(p - vec2(0.0, 5.0)), 0.0);
	float shadow = shadow_strength * (1.0 - smoothstep(0.0, shadow_margin - 5.0, shadow_edge));
	COLOR = vec4(ink * fill, fill + (1.0 - fill) * shadow);
}
