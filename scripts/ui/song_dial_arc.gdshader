shader_type canvas_item;
render_mode unshaded;

uniform vec2 star_center;
uniform float arc_radius;
uniform float halo_radius;
uniform float slot_angle;
uniform vec2 ticks[5]; // Each visible slot supplies its angle and current opacity.
varying vec2 position;

void vertex() {
	position = VERTEX;
}

void fragment() {
	vec2 from_star = position - star_center;
	vec2 radial = from_star + vec2(arc_radius, 0.0);
	float angle = atan(radial.y, radial.x);
	float dist_to_arc = length(radial) - arc_radius;

	// Integrate the curve and its marks across a screen pixel even at phone scale.
	float pixel = max(length(dFdx(position)), 0.001);
	float taper = 1.0 - smoothstep(0.23, 1.00, abs(angle));
	float half_width = 0.5 * max(1.15, 1.52 * pixel) * mix(0.65, 1.0, taper);
	float rim = 1.0 - smoothstep(half_width - 0.5 * pixel, half_width + 0.5 * pixel, abs(dist_to_arc));

	// The short inner scale stays at the focus, while its divisions turn with the songs.
	float window = 1.0 - smoothstep(0.24, 0.43, abs(angle));
	float inner_rim = (1.0 - smoothstep(0.0, pixel, abs(dist_to_arc + 13.0))) * window * 0.67;
	int nearest = clamp(int(round((angle - ticks[0].x) / slot_angle)), 0, 4);
	vec2 tick = ticks[nearest];
	float phase = (angle - tick.x) / slot_angle;
	float division = round(phase * 4.0);
	float is_major = 1.0 - step(0.5, abs(division));
	float tick_length = mix(4.0, 11.0, is_major);
	float along_tick = max(max(-tick_length - dist_to_arc, dist_to_arc + 1.0), 0.0);
	float across_tick = (phase - division * 0.25) * slot_angle * length(radial);
	float mark = 1.0 - smoothstep(0.0, pixel, length(vec2(along_tick, across_tick)));
	mark *= tick.y * mix(window * 0.66, 0.90, is_major) * (1.0 - step(0.51, abs(phase)));
	float arc = max(max(rim, inner_rim), mark) * 0.94 * (1.0 - smoothstep(0.61, 0.99, abs(angle)));

	float radius = length(from_star) / halo_radius;
	float aa = max(0.5 * fwidth(radius), 0.001);
	float core = 1.0 - smoothstep(0.152 - aa, 0.152 + aa, radius);

	// A small bright center and a wider, dimmer halo share the dial's live tint.
	float radius_sq = radius * radius;
	float halo = (0.54 * exp(-20.0 * radius_sq) + 0.19 * exp(-4.4 * radius_sq))
			* (1.0 - smoothstep(0.80, 1.0, radius));
	float whitening = 0.76 + 0.16 * (1.0 - smoothstep(0.04, 0.15, radius));
	vec3 light = mix(COLOR.rgb, vec3(1.0), core * whitening);
	float star = core + (1.0 - core) * halo;
	COLOR = vec4(light, COLOR.a * (star + (1.0 - star) * arc));
}
