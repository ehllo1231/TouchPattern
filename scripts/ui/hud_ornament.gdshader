shader_type canvas_item;
render_mode unshaded;

uniform vec2 rect_size;
uniform bool wave_rules = false;

// Fraction of a screen pixel covered by a horizontal band centered on y = 0.
float band_coverage(float y, float half_height, float pixel_height) {
	float overlap = min(y + 0.5 * pixel_height, half_height) - max(y - 0.5 * pixel_height, -half_height);
	return clamp(overlap / pixel_height, 0.0, 1.0);
}

void fragment() {
	vec2 p = (UV - 0.5) * rect_size;
	vec2 pixel = max(fwidth(p), vec2(0.0001));
	vec2 d = abs(p);

	// Integrate the four curved arms across the pixel, including their narrow tips.
	vec2 radius = vec2(9.2, 9.7);
	float bend = 0.25;
	float star = 0.0;
	if (!wave_rules && d.x < radius.x + pixel.x && d.y < radius.y + pixel.y) {
		for (int i = 0; i < 4; i++) {
			float x = abs(p.x + ((float(i) + 0.5) / 4.0 - 0.5) * pixel.x) / radius.x;
			float half_height = radius.y * max(bend * (1.0 - x) / (x + bend), 0.0);
			star += 0.25 * band_coverage(d.y, half_height, pixel.y);
		}
	}
	vec2 q = d / radius + bend;
	float contour = q.x * q.y - bend * (1.0 + bend);
	float rim = exp(-abs(contour) / length(q.yx / radius));

	// Integrate the thin stroke across the pixel, even when the preview is scaled down.
	float stroke = band_coverage(d.y, 0.5 * max(1.0, pixel.y), pixel.y);
	vec2 ends = wave_rules ? vec2(50.0, 190.0) : vec2(22.0, 136.0);
	float cap = clamp(0.5 + (d.x - ends.x) / pixel.x, 0.0, 1.0);
	float fade = pow(clamp((ends.y - d.x) / (ends.y - ends.x), 0.0, 1.0), 1.4);
	float line = stroke * cap * fade * (wave_rules ? 0.82 : 0.95);
	float halo = wave_rules ? 0.0 : 0.10 * exp(-dot(p, p) / 76.0);
	float ink = max(star, line);
	vec3 tint = mix(COLOR.rgb, vec3(1.0), 0.30 * rim * star + 0.20 * line);
	COLOR = vec4(tint, COLOR.a * (ink + halo * (1.0 - ink)));
}
