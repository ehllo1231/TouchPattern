shader_type canvas_item;
render_mode unshaded;

uniform vec2 rect_size;
uniform float radius;
uniform float range_percent : hint_range(0.0, 100.0) = 50.0;

void fragment() {
	vec2 p = (UV - 0.5) * rect_size;
	vec2 d = abs(p);
	float pixel = max(fwidth(p.y), 0.0001);

	// A continuous circular stroke with a one-screen-pixel antialiased edge.
	float distance_to_ring = abs(length(p) - radius);
	float half_width = 0.5 * max(0.95, pixel);
	float stroke = clamp(0.5 + (half_width - distance_to_ring) / pixel, 0.0, 1.0);
	float arc = 0.0;
	if (stroke > 0.0 && range_percent > 0.0) {
		// Each quadrant fades from its side marker to an adjustable cutoff.
		float angle = atan(d.y, max(d.x, 0.0001));
		arc = stroke * (1.0 - smoothstep(0.0, 0.5 * PI * range_percent / 100.0, angle));
	}

	float edge = (abs(d.x - radius) + d.y - 4.2) * 0.707107;
	float diamond = clamp(0.5 - edge / pixel, 0.0, 1.0);
	COLOR.a *= max(0.68 * arc, 0.85 * diamond);
}
