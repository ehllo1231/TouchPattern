shader_type canvas_item;
render_mode unshaded;

uniform vec2 quad_size = vec2(0.0);
uniform vec2 progress = vec2(0.0); // Flight and rim contact, each normalized separately.
uniform vec2 intensity = vec2(1.0); // Trail and rim brightness.

// Premultiplied contribution for blending the star with its own trail and reflection.
vec4 star_glow(vec2 relative_position, vec3 accent) {
	float radius = length(relative_position) * 2.0;
	float edge = max(fwidth(radius) * 0.5, 0.012);
	float disc = 1.0 - smoothstep(0.25 - edge, 0.25 + edge, radius);
	float halo = 0.48 * exp(-5.5 * radius * radius) * (1.0 - smoothstep(0.80, 1.0, radius));
	float alpha = disc + (1.0 - disc) * halo;
	float center = (1.0 - smoothstep(0.08, 0.28, radius)) * disc;
	vec3 light = mix(accent, vec3(0.96), 0.72 * center);
	return vec4(light * alpha, alpha);
}

void fragment() {
	vec4 color;
	if (quad_size.y == 0.0) {
		color = star_glow(UV - 0.5, COLOR.rgb);
	} else {
		// The moving quad is rotated so positive X points from its star to the rim.
		float width = quad_size.y / 1.6;
		float distance_to_rim = quad_size.x - quad_size.y;
		vec2 p = UV * quad_size - vec2(quad_size.y * 0.5);
		float t = progress.x;
		float center_x = distance_to_rim * smoothstep(0.0, 1.0, t);
		vec2 from_core = p - vec2(center_x, 0.0);
		float speed = sin(t * PI);
		float tighten = 1.0 - 0.42 * smoothstep(0.2, 1.0, t);
		vec2 body = width * vec2(tighten + 0.25 * speed, tighten - 0.18 * speed);
		color = star_glow(from_core / body, COLOR.rgb) * (1.0 - smoothstep(0.73, 1.0, t));

		// Keep the tapered trail between the fixed launch point and the moving core.
		float tail = clamp(-from_core.x / (width * 0.29), 0.0, 1.0);
		float thickness = max(0.2, width * 0.06 * (1.0 - tail));
		float across = from_core.y / thickness;
		float trail = (1.0 - smoothstep(0.0, 1.0, tail)) * exp(-across * across);
		trail *= step(0.0, p.x) * step(from_core.x, 0.0) * speed * 0.53 * intensity.x;
		color += vec4(mix(COLOR.rgb, vec3(0.94), 0.27), 1.0) * trail;

		float u = progress.y;
		float rim_length = width * mix(0.14, 0.39, smoothstep(0.0, 0.75, u));
		vec2 reflected = (p - vec2(distance_to_rim, 0.0)) / vec2(1.14, rim_length);
		float rim = exp(-dot(reflected, reflected)) * smoothstep(0.0, 0.34, u);
		rim *= (1.0 - smoothstep(0.34, 1.0, u)) * 0.77 * intensity.y;
		color += vec4(mix(COLOR.rgb, vec3(0.98), 0.69), 1.0) * rim;
	}
	COLOR = vec4(color.rgb / max(color.a, 0.0001), min(color.a, 1.0) * COLOR.a);
}
