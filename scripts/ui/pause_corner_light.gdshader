shader_type canvas_item;
render_mode unshaded, blend_add;

uniform float brightness : hint_range(0.0, 1.0) = 0.46;
uniform float halo_strength : hint_range(0.0, 1.0) = 0.56;

float falloff(float distance_in_half_widths) {
	return exp2(-distance_in_half_widths * distance_in_half_widths);
}

void fragment() {
	vec2 viewport = 1.0 / SCREEN_PIXEL_SIZE;
	float short_side = min(viewport.x, viewport.y);
	// Give the wisps a little more reach on tall phones while keeping them in the corners.
	float portrait = smoothstep(1.0, 1.8, viewport.y / viewport.x);
	vec2 scale = short_side * mix(vec2(1.0), vec2(1.15, 1.30), portrait);
	bool violet = UV.y < 0.5;
	vec2 corner = (violet ? UV : 1.0 - UV) * viewport / scale;
	float span = violet ? 0.3206 : 0.4083;
	float t = corner.x / span;
	// Low, broad reflected light fills the opposite corners without introducing more filaments.
	vec2 atmosphere_scale = viewport / short_side;
	vec2 violet_air = (UV - vec2(0.10, 0.86)) * atmosphere_scale * vec2(5.2, 6.0);
	vec2 blue_air = (UV - vec2(0.84, 0.17)) * atmosphere_scale * vec2(6.0, 5.5);
	vec3 light = vec3(0.034, 0.0, 0.062) * exp2(-dot(violet_air, violet_air))
			+ vec3(0.0, 0.020, 0.046) * exp2(-dot(blue_air, blue_air));
	if (t < 1.22 && corner.y < 0.48) {
		// Height and tangent of each filament, measured from its viewport corner.
		vec4 curve = violet ? vec4(-0.0381, -0.1226, 0.1746, -0.2263)
				: vec4(0.3665, -1.1061, 1.0511, -0.5963);
		float height = (((curve.x * t + curve.y) * t + curve.z) * t + curve.w) * t
				+ (violet ? 0.2126 : 0.2853);
		float slope = (((4.0 * curve.x * t + 3.0 * curve.y) * t + 2.0 * curve.z) * t
				+ curve.w) * scale.y / (span * scale.x);
		float distance_to_curve = abs(corner.y - height) * (scale.y / short_side)
				* inversesqrt(1.0 + slope * slope);
		float along = corner.x - (violet ? 0.151 : 0.141);
		float crest = falloff(along / 0.029);
		float plume = falloff(along / 0.057);
		float length_fade = falloff(along / (violet ? 0.099 : 0.114));
		vec3 hue = violet ? vec3(0.61, 0.063, 0.90) : vec3(0.0, 0.84, 0.94);

		float haze = falloff(distance_to_curve / 0.039) * 0.085 * length_fade
				+ falloff(distance_to_curve / 0.013) * 0.20 * plume
				+ falloff(distance_to_curve / 0.0036) * 0.29 * crest;
		// Retain a continuous hairline when the viewport is narrower than the reference.
		float core_width = max(0.00043, 0.48 / short_side);
		float core = falloff(distance_to_curve / core_width);
		light += hue * (haze * halo_strength + length_fade * core * 0.84)
				+ vec3(1.0) * crest * core * 0.98;
	}
	COLOR = vec4(light * brightness * COLOR.rgb, COLOR.a);
}
