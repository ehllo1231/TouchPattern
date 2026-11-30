shader_type canvas_item;
render_mode unshaded;

uniform vec2 rect_size;
uniform float spacing = 13.0;
uniform float distance_px = 72.0;
uniform float period_beats = 2.0;
uniform float fade_beats = 2.0;
uniform float cycle_beat = -1.0;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * rect_size;
	float width_px = max(dot(fwidth(p), vec2(0.7071)), 0.001);
	float offset = distance_px * (1.0 - cycle_beat / period_beats);
	float opacity = fade_beats > 0.0 ? smoothstep(0.0, max(fade_beats, 0.001), cycle_beat) : 1.0;
	float alpha = 0.0;
	float pulse = 0.0;
	if (cycle_beat >= 0.0 && distance_px > 0.0) {
		pulse = 1.0 - smoothstep(0.0, 0.25, cycle_beat);
	}
	for (int i = 0; i < 3; i++) {
		float y = abs(p.y - float(i - 1) * spacing);
		float radius = 3.6 - float(i) * 0.7;
		float weight = 0.9 - float(i) * 0.32;
		float center = (abs(p.x) + y - radius) * 0.7071;
		float fill = clamp(0.5 - center / width_px, 0.0, 1.0);
		alpha = max(alpha, fill * weight);
		if (cycle_beat >= 0.0 && distance_px > 0.0) {
			float edge = abs((abs(abs(p.x) - offset) + y - radius) * 0.7071);
			float outline = clamp((0.52 - edge) / width_px + 0.5, 0.0, min(1.0, 1.04 / width_px));
			alpha = max(alpha, outline * weight * opacity);
		}
	}
	COLOR = vec4(mix(COLOR.rgb, vec3(1.0), pulse * 0.20), COLOR.a * alpha);
}
