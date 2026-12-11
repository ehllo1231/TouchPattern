shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform int kind = 0;
uniform float half_extent = 86.0;
uniform float intensity = 1.0;
uniform bool focus_visible = false;
uniform vec2 outer_strength = vec2(0.40, 0.17); // Resume, secondary actions
uniform vec2 outer_radius = vec2(5.4, 3.8);
uniform vec2 inner_strength = vec2(0.70, 0.33);

// Distance to a stroke with round caps, in button design units.
float segment(vec2 p, vec2 a, vec2 b) {
	vec2 v = b - a;
	return length(p - a - v * clamp(dot(p - a, v) / dot(v, v), 0.0, 1.0));
}

float play_icon(vec2 p) {
	vec2 a = vec2(-10.0, -17.5), b = vec2(17.0, 0.0), c = vec2(-10.0, 17.5);
	return min(segment(p, a, b), min(segment(p, b, c), segment(p, c, a)));
}

float restart_icon(vec2 p) {
	// The arrow follows the circle clockwise to its open end on the right.
	const float radius = 13.0;
	vec2 tip = radius * vec2(0.91355, -0.40674);
	vec2 tail = radius * vec2(0.97815, 0.20791);
	float arc = abs(length(p) - radius);
	if (p.x > 0.0 && p.y > -0.44523 * p.x && p.y < 0.21256 * p.x) {
		arc = min(length(p - tip), length(p - tail));
	}
	return min(arc, min(segment(p, tip, tip - vec2(0.0, 6.1)), segment(p, tip, tip - vec2(6.1, 0.0))));
}

float select_icon(vec2 p) {
	float list = segment(p, vec2(-13.1, -11.4), vec2(4.0, -11.4));
	list = min(list, segment(p, vec2(-13.1, -2.5), vec2(0.5, -2.5)));
	list = min(list, segment(p, vec2(-13.1, 6.6), vec2(-4.1, 6.6)));
	float head = abs(length(p - vec2(7.4, 8.6)) - 4.3);
	vec2 top = vec2(11.7, -11.6);
	float stem = segment(p, vec2(11.7, 8.6), top);
	float flag = segment(p, top, vec2(16.9, -5.6));
	flag = min(flag, segment(p, vec2(16.9, -5.6), vec2(17.4, -3.7)));
	flag = min(flag, segment(p, vec2(17.4, -3.7), vec2(16.7, -2.3)));
	return min(min(list, head), min(stem, flag));
}

float gear_icon(vec2 p, float radial) {
	// Fold the six teeth onto the upward axis using only mirrors and a 60° rotation.
	vec2 q = abs(p);
	if (q.x > 0.57735 * q.y) {
		q = vec2(abs(0.5 * q.x - 0.86603 * q.y), 0.86603 * q.x + 0.5 * q.y);
	}
	vec2 tip = vec2(1.95, 9.2), root = vec2(2.2, 7.1);
	float tooth = min(segment(q, vec2(0.0, tip.y), tip), segment(q, tip, root));
	tooth = min(tooth, segment(q, root, vec2(3.5, 6.06218)));
	return min(tooth, abs(radial - 2.55));
}

void fragment() {
	vec2 p = (2.0 * UV - 1.0) * half_extent;
	float aa = max(0.05, 0.5 * length(dFdx(p)));
	float radial = length(p);
	bool primary = kind == 0;
	bool gear = kind == 3;
	if (radial > half_extent) {
		discard;
	}

	vec4 light;
	vec3 focus_color;
	if (gear) {
		float distance_to_gear = gear_icon(p, radial);
		float ink = 1.0 - smoothstep(0.49 - aa, 0.49 + aa, distance_to_gear);
		focus_color = vec3(0.60, 0.62, 0.69);
		vec3 core_color = focus_color * (1.0 + (intensity - 1.0) * 0.20);
		float glow = 0.055 * exp(-distance_to_gear);
		light = mix(vec4(focus_color * glow, glow), vec4(core_color, 1.0), ink);
	} else {
		float d;
		float half_width = 0.98;
		if (primary) {
			d = abs(radial - 50.0);
			half_width = 1.08;
			if (radial < 36.0) {
				float triangle = play_icon(p);
				if (triangle < d) {
					d = triangle;
					half_width = 1.24;
				}
			}
		} else {
			d = kind == 1 ? restart_icon(p) : select_icon(p);
		}

		float core = 1.0 - smoothstep(half_width - aa, half_width + aa, d);
		vec3 outer_color = primary ? vec3(0.54, 0.12, 0.85) : vec3(0.59, 0.55, 0.68);
		vec3 inner_color = primary ? vec3(0.71, 0.36, 1.0) : vec3(0.74, 0.76, 0.82);
		vec3 core_color = primary ? vec3(0.99, 0.955, 1.0) : vec3(0.88, 0.89, 0.93);
		float outer = primary ? outer_strength.x * exp(-d / outer_radius.x) : outer_strength.y * exp(-d / outer_radius.y);
		float inner = primary ? inner_strength.x * exp(-d / 2.25) : inner_strength.y * exp(-d * d / 1.12);
		float fade = 1.0 - smoothstep(half_extent - 5.0, half_extent, radial);
		outer = min(1.0, outer * intensity) * fade;
		inner = min(1.0, inner * intensity);
		light = vec4(outer_color * outer, outer);
		light = mix(light, vec4(inner_color, 1.0), inner);
		light = mix(light, vec4(core_color, 1.0), core);
		focus_color = inner_color;
	}

	if (focus_visible) {
		float marker;
		if (primary || gear) {
			float ring = abs(radial - (primary ? 55.0 : 14.2));
			marker = (1.0 - smoothstep(0.65 - aa, 0.65 + aa, ring))
				* (1.0 - smoothstep(0.25, 0.28, abs(p.y) / max(0.01, radial)));
		} else {
			float dash = segment(vec2(abs(p.x), p.y), vec2(23.0, 0.0), vec2(28.0, 0.0));
			marker = 1.0 - smoothstep(0.65 - aa, 0.65 + aa, dash);
		}
		light = mix(light, vec4(focus_color, 1.0), marker * 0.85);
	}
	COLOR = light;
}
